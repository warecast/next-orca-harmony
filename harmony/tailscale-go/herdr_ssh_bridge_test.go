package main

import (
	"bufio"
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/binary"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
	"golang.org/x/crypto/ssh"
)

func intPtr(v int) *int {
	return &v
}

type mockSSHMode int

const (
	mockSSHModeFramed mockSSHMode = iota
	mockSSHModeHcMissing
)

type mockSSHServer struct {
	addr        string
	hostFP      string
	listener    net.Listener
	cfg         *ssh.ServerConfig
	mode        mockSSHMode
	done        chan struct{}
}

func startMockSSHServer(t *testing.T, authorizedKey ssh.PublicKey, mode mockSSHMode) *mockSSHServer {
	t.Helper()
	_, hostPriv, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		t.Fatalf("generate host key: %v", err)
	}
	hostSigner, err := ssh.NewSignerFromKey(hostPriv)
	if err != nil {
		t.Fatalf("host signer: %v", err)
	}

	var authBytes []byte
	if authorizedKey != nil {
		authBytes = authorizedKey.Marshal()
	}

	srvCfg := &ssh.ServerConfig{
		PublicKeyCallback: func(_ ssh.ConnMetadata, key ssh.PublicKey) (*ssh.Permissions, error) {
			if len(authBytes) > 0 && bytes.Equal(key.Marshal(), authBytes) {
				return &ssh.Permissions{}, nil
			}
			return nil, errors.New("public key rejected")
		},
	}
	srvCfg.AddHostKey(hostSigner)

	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen mock ssh: %v", err)
	}

	s := &mockSSHServer{
		addr:     ln.Addr().String(),
		hostFP:   ssh.FingerprintSHA256(hostSigner.PublicKey()),
		listener: ln,
		cfg:      srvCfg,
		mode:     mode,
		done:     make(chan struct{}),
	}

	go s.serve()
	t.Cleanup(func() {
		_ = ln.Close()
		<-s.done
	})
	return s
}

func (s *mockSSHServer) hostPort(t *testing.T) (string, int) {
	t.Helper()
	host, portStr, err := net.SplitHostPort(s.addr)
	if err != nil {
		t.Fatalf("split addr: %v", err)
	}
	port, err := strconv.Atoi(portStr)
	if err != nil {
		t.Fatalf("parse port: %v", err)
	}
	return host, port
}

func (s *mockSSHServer) serve() {
	defer close(s.done)
	for {
		conn, err := s.listener.Accept()
		if err != nil {
			return
		}
		go s.handleConn(conn)
	}
}

func (s *mockSSHServer) handleConn(raw net.Conn) {
	defer raw.Close()
	sshConn, chans, reqs, err := ssh.NewServerConn(raw, s.cfg)
	if err != nil {
		return
	}
	defer sshConn.Close()
	go func() {
		for req := range reqs {
			if req.WantReply {
				_ = req.Reply(true, nil)
			}
		}
	}()
	for newChan := range chans {
		if newChan.ChannelType() != "session" {
			_ = newChan.Reject(ssh.UnknownChannelType, "unsupported channel type")
			continue
		}
		ch, chReqs, err := newChan.Accept()
		if err != nil {
			continue
		}
		go s.handleSession(ch, chReqs)
	}
}

func (s *mockSSHServer) handleSession(ch ssh.Channel, reqs <-chan *ssh.Request) {
	defer ch.Close()
	for req := range reqs {
		if req.Type != "exec" {
			if req.WantReply {
				_ = req.Reply(false, nil)
			}
			continue
		}
		if req.WantReply {
			_ = req.Reply(true, nil)
		}
		if s.mode == mockSSHModeHcMissing {
			_, _ = io.WriteString(ch.Stderr(), "sh: hc: command not found\n")
			_, _ = ch.SendRequest("exit-status", false, ssh.Marshal(struct{ Status uint32 }{Status: 127}))
			return
		}
		s.serveFramedHc(ch)
		return
	}
}

func (s *mockSSHServer) serveFramedHc(ch ssh.Channel) {
	br := bufio.NewReader(ch)
	line, err := br.ReadString('\n')
	if err != nil {
		return
	}
	if !strings.Contains(line, `"method":"hello"`) {
		return
	}
	reply := `{"jsonrpc":"2.0","id":1,"result":{"generation":1,"framed":true,"core":{"id":"mock","name":"mock-host"},"version":"0.1.23"}}` + "\n"
	if _, err := io.WriteString(ch, reply); err != nil {
		return
	}

	for {
		raw, err := readHerdrFrame(br)
		if err != nil {
			return
		}
		frame, err := decodeHerdrFrameBytes(raw)
		if err != nil {
			return
		}
		switch frame.Channel {
		case 0:
			// Echo JSON-RPC result on channel 0 for terminal.list.
			respPayload := []byte(`{"jsonrpc":"2.0","id":2,"result":{"terminals":[{"address":"t1","state":"running"}]}}`)
			out, err := encodeHerdrFrame(herdrFrame{Channel: 0, Kind: herdrKindData, Payload: respPayload})
			if err != nil {
				return
			}
			if _, err := ch.Write(out); err != nil {
				return
			}
		case 1:
			// Echo PTY/control frames on channel 1 with a prefix for DATA.
			if frame.Kind == herdrKindData {
				echo := append([]byte("echo:"), frame.Payload...)
				out, err := encodeHerdrFrame(herdrFrame{Channel: 1, Kind: herdrKindData, Payload: echo})
				if err != nil {
					return
				}
				if _, err := ch.Write(out); err != nil {
					return
				}
			} else if frame.Kind == herdrKindResize || frame.Kind == herdrKindCredit {
				out, err := encodeHerdrFrame(frame)
				if err != nil {
					return
				}
				if _, err := ch.Write(out); err != nil {
					return
				}
			}
		}
	}
}

func TestHerdrFramingRoundTripAndLimits(t *testing.T) {
	t.Run("round trip all frame kinds including empty payload", func(t *testing.T) {
		for kind := uint8(herdrKindData); kind <= herdrKindSizeControl; kind++ {
			payload := []byte("payload")
			if kind == herdrKindClose {
				payload = nil
			}
			raw, err := encodeHerdrFrame(herdrFrame{Channel: uint32(kind + 10), Kind: kind, Payload: payload})
			if err != nil {
				t.Fatalf("encode kind %d: %v", kind, err)
			}
			decoded, err := decodeHerdrFrameBytes(raw)
			if err != nil {
				t.Fatalf("decode kind %d: %v", kind, err)
			}
			if decoded.Channel != uint32(kind+10) || decoded.Kind != kind || !bytes.Equal(decoded.Payload, payload) {
				t.Fatalf("round trip mismatch for kind %d: %+v", kind, decoded)
			}
		}
	})

	t.Run("reject truncated and oversized frames", func(t *testing.T) {
		if _, err := decodeHerdrFrameBytes([]byte{1, 2, 3}); !errors.Is(err, errHerdrFrameTooShort) {
			t.Fatalf("expected errHerdrFrameTooShort, got %v", err)
		}
		var oversizedHdr [herdrFrameHeaderBytes]byte
		binary.LittleEndian.PutUint32(oversizedHdr[5:9], herdrMaxPayloadBytes+1)
		if _, err := readHerdrFrame(bytes.NewReader(oversizedHdr[:])); !errors.Is(err, errHerdrPayloadLimit) {
			t.Fatalf("expected errHerdrPayloadLimit, got %v", err)
		}
		if _, err := encodeHerdrFrame(herdrFrame{Channel: 0, Kind: herdrKindData, Payload: make([]byte, herdrMaxPayloadBytes+1)}); !errors.Is(err, errHerdrPayloadLimit) {
			t.Fatalf("expected errHerdrPayloadLimit on encode, got %v", err)
		}
		var shortPayload [herdrFrameHeaderBytes + 2]byte
		binary.LittleEndian.PutUint32(shortPayload[5:9], 10)
		if _, err := decodeHerdrFrameBytes(shortPayload[:]); !errors.Is(err, errHerdrLengthInvalid) {
			t.Fatalf("expected errHerdrLengthInvalid, got %v", err)
		}
	})

	t.Run("bufio reader continuity after hello newline", func(t *testing.T) {
		helloLine := []byte(`{"jsonrpc":"2.0","id":1,"result":{"generation":1,"framed":true}}` + "\n")
		afterFrame, err := encodeHerdrFrame(herdrFrame{Channel: 0, Kind: herdrKindData, Payload: []byte(`{"ok":true}`)})
		if err != nil {
			t.Fatalf("encode after frame: %v", err)
		}
		stream := append(append([]byte{}, helloLine...), afterFrame...)
		br := bufio.NewReader(bytes.NewReader(stream))
		var sent bytes.Buffer
		res, err := performHerdrHello(&sent, br, 2*time.Second)
		if err != nil {
			t.Fatalf("performHerdrHello: %v", err)
		}
		if !bytes.Contains(res, []byte(`"framed":true`)) {
			t.Fatalf("unexpected hello result: %s", res)
		}
		gotRaw, err := readHerdrFrame(br)
		if err != nil {
			t.Fatalf("readHerdrFrame after hello: %v", err)
		}
		got, err := decodeHerdrFrameBytes(gotRaw)
		if err != nil {
			t.Fatalf("decode after hello: %v", err)
		}
		if string(got.Payload) != `{"ok":true}` {
			t.Fatalf("unexpected payload after hello: %s", got.Payload)
		}
	})
}

func TestHerdrGenerateKeypair(t *testing.T) {
	kp := generateHerdrKeypair()
	if !kp.OK {
		t.Fatalf("generateHerdrKeypair failed: %s", kp.Error)
	}
	signer, err := ssh.ParsePrivateKey([]byte(kp.PrivateKeyOpenSSH))
	if err != nil {
		t.Fatalf("parse private key: %v", err)
	}
	pub, _, _, _, err := ssh.ParseAuthorizedKey([]byte(kp.AuthorizedKey))
	if err != nil {
		t.Fatalf("parse authorized key: %v", err)
	}
	if kp.Fingerprint != ssh.FingerprintSHA256(pub) {
		t.Fatalf("fingerprint mismatch: got %s want %s", kp.Fingerprint, ssh.FingerprintSHA256(pub))
	}
	if !bytes.Equal(signer.PublicKey().Marshal(), pub.Marshal()) {
		t.Fatalf("signer public key does not match authorized key")
	}
}

func TestHerdrBridgeHostKeyUnknownAndMismatch(t *testing.T) {
	kp := generateHerdrKeypair()
	authPub, _, _, _, err := ssh.ParseAuthorizedKey([]byte(kp.AuthorizedKey))
	if err != nil {
		t.Fatalf("parse authorized key: %v", err)
	}
	srv := startMockSSHServer(t, authPub, mockSSHModeFramed)
	host, port := srv.hostPort(t)
	mgr := newHerdrBridgeManager()
	t.Cleanup(mgr.closeAll)
	dial := (&net.Dialer{Timeout: 3 * time.Second}).DialContext

	respUnknown := mgr.open(herdrOpenConfig{
		Host:                 host,
		Port:                 port,
		Username:             "tester",
		PrivateKey:           kp.PrivateKeyOpenSSH,
		AcceptUnknownHostKey: false,
		KeepaliveIntervalMs:  intPtr(0),
	}, dial)
	if respUnknown.OK || respUnknown.ErrorCode != herdrErrorHostKeyUnknown {
		t.Fatalf("expected host_key_unknown, got %+v", respUnknown)
	}
	if respUnknown.HostKeyFingerprint != srv.hostFP {
		t.Fatalf("expected fingerprint %s, got %s", srv.hostFP, respUnknown.HostKeyFingerprint)
	}

	respMismatch := mgr.open(herdrOpenConfig{
		Host:                       host,
		Port:                       port,
		Username:                   "tester",
		PrivateKey:                 kp.PrivateKeyOpenSSH,
		ExpectedHostKeyFingerprint: "SHA256:0000000000000000000000000000000000000000000",
		KeepaliveIntervalMs:        intPtr(0),
	}, dial)
	if respMismatch.OK || respMismatch.ErrorCode != herdrErrorHostKeyMismatch {
		t.Fatalf("expected host_key_mismatch, got %+v", respMismatch)
	}
	if respMismatch.HostKeyFingerprint != srv.hostFP {
		t.Fatalf("expected actual fingerprint %s, got %s", srv.hostFP, respMismatch.HostKeyFingerprint)
	}
}

func TestHerdrBridgeAuthFailedAndHcMissing(t *testing.T) {
	serverKP := generateHerdrKeypair()
	wrongKP := generateHerdrKeypair()
	authPub, _, _, _, err := ssh.ParseAuthorizedKey([]byte(serverKP.AuthorizedKey))
	if err != nil {
		t.Fatalf("parse authorized key: %v", err)
	}
	dial := (&net.Dialer{Timeout: 3 * time.Second}).DialContext

	t.Run("auth_failed", func(t *testing.T) {
		srv := startMockSSHServer(t, authPub, mockSSHModeFramed)
		host, port := srv.hostPort(t)
		mgr := newHerdrBridgeManager()
		t.Cleanup(mgr.closeAll)

		resp := mgr.open(herdrOpenConfig{
			Host:                       host,
			Port:                       port,
			Username:                   "tester",
			PrivateKey:                 wrongKP.PrivateKeyOpenSSH,
			ExpectedHostKeyFingerprint: srv.hostFP,
			KeepaliveIntervalMs:        intPtr(0),
		}, dial)
		if resp.OK || resp.ErrorCode != herdrErrorAuthFailed {
			t.Fatalf("expected auth_failed, got %+v", resp)
		}
	})

	t.Run("hc_missing", func(t *testing.T) {
		srv := startMockSSHServer(t, authPub, mockSSHModeHcMissing)
		host, port := srv.hostPort(t)
		mgr := newHerdrBridgeManager()
		t.Cleanup(mgr.closeAll)

		resp := mgr.open(herdrOpenConfig{
			Host:                       host,
			Port:                       port,
			Username:                   "tester",
			PrivateKey:                 serverKP.PrivateKeyOpenSSH,
			ExpectedHostKeyFingerprint: srv.hostFP,
			KeepaliveIntervalMs:        intPtr(0),
		}, dial)
		if resp.OK || resp.ErrorCode != herdrErrorHcMissing {
			t.Fatalf("expected hc_missing, got %+v", resp)
		}
	})
}

func TestHerdrBridgeEndToEndFramedWebSocket(t *testing.T) {
	kp := generateHerdrKeypair()
	authPub, _, _, _, err := ssh.ParseAuthorizedKey([]byte(kp.AuthorizedKey))
	if err != nil {
		t.Fatalf("parse authorized key: %v", err)
	}
	srv := startMockSSHServer(t, authPub, mockSSHModeFramed)
	host, port := srv.hostPort(t)
	mgr := newHerdrBridgeManager()
	t.Cleanup(mgr.closeAll)
	dial := (&net.Dialer{Timeout: 3 * time.Second}).DialContext

	resp := mgr.open(herdrOpenConfig{
		Host:                       host,
		Port:                       port,
		Username:                   "tester",
		PrivateKey:                 kp.PrivateKeyOpenSSH,
		ExpectedHostKeyFingerprint: srv.hostFP,
		KeepaliveIntervalMs:        intPtr(5000),
	}, dial)
	if !resp.OK {
		t.Fatalf("open bridge failed: %+v", resp)
	}
	if !bytes.Contains(resp.Hello, []byte(`"framed":true`)) {
		t.Fatalf("expected framed hello result, got %s", resp.Hello)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	// Missing token must be rejected with 401.
	_, httpResp, err := websocket.Dial(ctx, resp.WSUrl, nil)
	if err == nil || httpResp == nil || httpResp.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401 for missing token, got resp=%v err=%v", httpResp, err)
	}

	// Wrong token must be rejected with 401.
	_, httpResp, err = websocket.Dial(ctx, resp.WSUrl, &websocket.DialOptions{
		HTTPHeader: http.Header{"Authorization": {"Bearer wrong-token"}},
	})
	if err == nil || httpResp == nil || httpResp.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401 for wrong token, got resp=%v err=%v", httpResp, err)
	}

	// Valid token succeeds.
	validHdr := http.Header{"Authorization": {"Bearer " + resp.WSToken}}
	wsConn, _, err := websocket.Dial(ctx, resp.WSUrl, &websocket.DialOptions{HTTPHeader: validHdr})
	if err != nil {
		t.Fatalf("dial valid ws: %v", err)
	}
	defer wsConn.CloseNow()

	// Concurrent second WS client must be rejected with 409.
	_, httpResp2, err := websocket.Dial(ctx, resp.WSUrl, &websocket.DialOptions{HTTPHeader: validHdr})
	if err == nil || httpResp2 == nil || httpResp2.StatusCode != http.StatusConflict {
		t.Fatalf("expected 409 for second ws client, got resp=%v err=%v", httpResp2, err)
	}

	// Channel 0 JSON-RPC round-trip.
	rpcFrame, _ := encodeHerdrFrame(herdrFrame{
		Channel: 0,
		Kind:    herdrKindData,
		Payload: []byte(`{"jsonrpc":"2.0","id":2,"method":"terminal.list","params":{}}`),
	})
	if err := wsConn.Write(ctx, websocket.MessageBinary, rpcFrame); err != nil {
		t.Fatalf("write rpc frame: %v", err)
	}
	msgType, rawReply, err := wsConn.Read(ctx)
	if err != nil || msgType != websocket.MessageBinary {
		t.Fatalf("read rpc reply: type=%v err=%v", msgType, err)
	}
	replyFrame, err := decodeHerdrFrameBytes(rawReply)
	if err != nil || replyFrame.Channel != 0 || !bytes.Contains(replyFrame.Payload, []byte(`"address":"t1"`)) {
		t.Fatalf("unexpected rpc reply frame: %+v err=%v", replyFrame, err)
	}

	// Channel 1 PTY DATA + RESIZE + CREDIT round-trip.
	ptyIn, _ := encodeHerdrFrame(herdrFrame{Channel: 1, Kind: herdrKindData, Payload: []byte("ls\n")})
	if err := wsConn.Write(ctx, websocket.MessageBinary, ptyIn); err != nil {
		t.Fatalf("write pty data: %v", err)
	}
	_, ptyRaw, err := wsConn.Read(ctx)
	if err != nil {
		t.Fatalf("read pty echo: %v", err)
	}
	ptyFrame, err := decodeHerdrFrameBytes(ptyRaw)
	if err != nil || ptyFrame.Channel != 1 || ptyFrame.Kind != herdrKindData || string(ptyFrame.Payload) != "echo:ls\n" {
		t.Fatalf("unexpected pty echo: %+v err=%v", ptyFrame, err)
	}

	resizePayload := make([]byte, 4)
	binary.LittleEndian.PutUint16(resizePayload[0:2], 120)
	binary.LittleEndian.PutUint16(resizePayload[2:4], 40)
	resizeFrame, _ := encodeHerdrFrame(herdrFrame{Channel: 1, Kind: herdrKindResize, Payload: resizePayload})
	if err := wsConn.Write(ctx, websocket.MessageBinary, resizeFrame); err != nil {
		t.Fatalf("write resize: %v", err)
	}
	_, resizeRaw, err := wsConn.Read(ctx)
	if err != nil {
		t.Fatalf("read resize echo: %v", err)
	}
	if !bytes.Equal(resizeRaw, resizeFrame) {
		t.Fatalf("resize echo mismatch")
	}

	creditPayload := make([]byte, 4)
	binary.LittleEndian.PutUint32(creditPayload, 4096)
	creditFrame, _ := encodeHerdrFrame(herdrFrame{Channel: 1, Kind: herdrKindCredit, Payload: creditPayload})
	if err := wsConn.Write(ctx, websocket.MessageBinary, creditFrame); err != nil {
		t.Fatalf("write credit: %v", err)
	}
	_, creditRaw, err := wsConn.Read(ctx)
	if err != nil {
		t.Fatalf("read credit echo: %v", err)
	}
	if !bytes.Equal(creditRaw, creditFrame) {
		t.Fatalf("credit echo mismatch")
	}

	mgr.closeBridge(resp.BridgeID)
	readCtx, readCancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer readCancel()
	if _, _, err := wsConn.Read(readCtx); err == nil {
		t.Fatalf("expected closed ws after closeBridge")
	}
}

func findLocalHcBinary() string {
	if p, err := exec.LookPath("hc"); err == nil {
		return p
	}
	if home, err := os.UserHomeDir(); err == nil && home != "" {
		candidate := filepath.Join(home, ".local", "bin", "hc")
		if info, err := os.Stat(candidate); err == nil && !info.IsDir() {
			return candidate
		}
	}
	return ""
}

func TestHerdrLiveLocalHcConnectSmoke(t *testing.T) {
	hcPath := findLocalHcBinary()
	if hcPath == "" {
		t.Skip("hc binary not found; skipping live smoke test")
	}
	statusCmd := exec.Command(hcPath, "server", "status")
	if out, err := statusCmd.CombinedOutput(); err != nil {
		t.Skipf("hc server not running (%v: %s); skipping live smoke test", err, strings.TrimSpace(string(out)))
	}

	cmd := exec.Command(hcPath, "connect")
	stdin, err := cmd.StdinPipe()
	if err != nil {
		t.Fatalf("stdin pipe: %v", err)
	}
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatalf("stdout pipe: %v", err)
	}
	if err := cmd.Start(); err != nil {
		t.Fatalf("start hc connect: %v", err)
	}
	defer func() {
		_ = stdin.Close()
		_ = cmd.Process.Kill()
		_ = cmd.Wait()
	}()

	br := bufio.NewReader(stdout)
	helloRaw, err := performHerdrHello(stdin, br, 5*time.Second)
	if err != nil {
		t.Fatalf("live performHerdrHello failed: %v", err)
	}
	t.Logf("live hc hello: %s", string(helloRaw))

	reqFrame, err := encodeHerdrFrame(herdrFrame{
		Channel: 0,
		Kind:    herdrKindData,
		Payload: []byte(`{"jsonrpc":"2.0","id":2,"method":"terminal.list","params":{}}`),
	})
	if err != nil {
		t.Fatalf("encode terminal.list frame: %v", err)
	}
	if _, err := stdin.Write(reqFrame); err != nil {
		t.Fatalf("write terminal.list frame: %v", err)
	}

	replyRaw, err := readHerdrFrame(br)
	if err != nil {
		t.Fatalf("read terminal.list frame: %v", err)
	}
	replyFrame, err := decodeHerdrFrameBytes(replyRaw)
	if err != nil {
		t.Fatalf("decode terminal.list frame: %v", err)
	}
	if replyFrame.Channel != 0 || replyFrame.Kind != herdrKindData {
		t.Fatalf("unexpected reply header: ch=%d kind=%d", replyFrame.Channel, replyFrame.Kind)
	}
	var rpcResp struct {
		ID     int             `json:"id"`
		Result json.RawMessage `json:"result"`
		Error  *herdrRPCError  `json:"error"`
	}
	if err := json.Unmarshal(replyFrame.Payload, &rpcResp); err != nil {
		t.Fatalf("unmarshal terminal.list reply: %v (payload=%s)", err, string(replyFrame.Payload))
	}
	if rpcResp.Error != nil || rpcResp.ID != 2 || len(rpcResp.Result) == 0 {
		t.Fatalf("unexpected terminal.list rpc response: %+v", rpcResp)
	}
	t.Logf("live hc terminal.list ok (%d bytes)", len(rpcResp.Result))
}

func startCustomMockSSHServer(t *testing.T, srvCfg *ssh.ServerConfig, onExec func(ch ssh.Channel, command string)) *mockSSHServer {
	t.Helper()
	_, hostPriv, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		t.Fatalf("generate host key: %v", err)
	}
	hostSigner, err := ssh.NewSignerFromKey(hostPriv)
	if err != nil {
		t.Fatalf("host signer: %v", err)
	}
	srvCfg.AddHostKey(hostSigner)

	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen mock ssh: %v", err)
	}
	s := &mockSSHServer{
		addr:     ln.Addr().String(),
		hostFP:   ssh.FingerprintSHA256(hostSigner.PublicKey()),
		listener: ln,
		cfg:      srvCfg,
		done:     make(chan struct{}),
	}

	go func() {
		defer close(s.done)
		for {
			conn, err := ln.Accept()
			if err != nil {
				return
			}
			go func(raw net.Conn) {
				defer raw.Close()
				sshConn, chans, reqs, err := ssh.NewServerConn(raw, srvCfg)
				if err != nil {
					return
				}
				defer sshConn.Close()
				go func() {
					for req := range reqs {
						if req.WantReply {
							_ = req.Reply(true, nil)
						}
					}
				}()
				for newChan := range chans {
					if newChan.ChannelType() != "session" {
						_ = newChan.Reject(ssh.UnknownChannelType, "unsupported")
						continue
					}
					ch, chReqs, err := newChan.Accept()
					if err != nil {
						continue
					}
					go func(c ssh.Channel, r <-chan *ssh.Request) {
						defer c.Close()
						for req := range r {
							if req.Type != "exec" {
								if req.WantReply {
									_ = req.Reply(false, nil)
								}
								continue
							}
							var payload struct {
								Command string
							}
							_ = ssh.Unmarshal(req.Payload, &payload)
							if req.WantReply {
								_ = req.Reply(true, nil)
							}
							onExec(c, payload.Command)
							return
						}
					}(ch, chReqs)
				}
			}(conn)
		}
	}()
	t.Cleanup(func() {
		_ = ln.Close()
		<-s.done
	})
	return s
}

func TestHerdrPasswordAndKeyBootstrap(t *testing.T) {
	t.Run("password auth succeeds and wrong password fails", func(t *testing.T) {
		srvCfg := &ssh.ServerConfig{
			PasswordCallback: func(_ ssh.ConnMetadata, pass []byte) (*ssh.Permissions, error) {
				if string(pass) == "s3cr3t" {
					return &ssh.Permissions{}, nil
				}
				return nil, errors.New("bad password")
			},
		}
		var s *mockSSHServer
		s = startCustomMockSSHServer(t, srvCfg, func(ch ssh.Channel, _ string) {
			s.serveFramedHc(ch)
		})
		host, port := s.hostPort(t)
		mgr := newHerdrBridgeManager()
		dial := (&net.Dialer{}).DialContext

		bad := mgr.open(herdrOpenConfig{
			Host:                       host,
			Port:                       port,
			Username:                   "dev",
			Password:                   "wrong",
			ExpectedHostKeyFingerprint: s.hostFP,
			KeepaliveIntervalMs:        intPtr(0),
		}, dial)
		if bad.OK || bad.ErrorCode != herdrErrorAuthFailed {
			t.Fatalf("expected auth_failed, got %+v", bad)
		}

		ok := mgr.open(herdrOpenConfig{
			Host:                       host,
			Port:                       port,
			Username:                   "dev",
			Password:                   "s3cr3t",
			ExpectedHostKeyFingerprint: s.hostFP,
			KeepaliveIntervalMs:        intPtr(0),
		}, dial)
		if !ok.OK || ok.BridgeID == "" {
			t.Fatalf("expected password bridge open ok, got %+v", ok)
		}
		mgr.closeBridge(ok.BridgeID)
	})

	t.Run("keyboard interactive auth succeeds and installs authorized key", func(t *testing.T) {
		keypair := generateHerdrKeypair()
		if !keypair.OK {
			t.Fatalf("generateHerdrKeypair failed: %s", keypair.Error)
		}
		var installedKey string
		srvCfg := &ssh.ServerConfig{
			KeyboardInteractiveCallback: func(_ ssh.ConnMetadata, challenge ssh.KeyboardInteractiveChallenge) (*ssh.Permissions, error) {
				answers, err := challenge("", "", []string{"Password:"}, []bool{false})
				if err != nil || len(answers) != 1 || answers[0] != "mac-pass" {
					return nil, errors.New("kbd-interactive rejected")
				}
				return &ssh.Permissions{}, nil
			},
		}
		var s *mockSSHServer
		s = startCustomMockSSHServer(t, srvCfg, func(ch ssh.Channel, command string) {
			if strings.Contains(command, "authorized_keys") {
				data, _ := io.ReadAll(ch)
				installedKey = strings.TrimSpace(string(data))
				_, _ = ch.SendRequest("exit-status", false, ssh.Marshal(struct{ Status uint32 }{Status: 0}))
				return
			}
			s.serveFramedHc(ch)
		})
		host, port := s.hostPort(t)
		mgr := newHerdrBridgeManager()
		dial := (&net.Dialer{}).DialContext

		res := mgr.open(herdrOpenConfig{
			Host:                       host,
			Port:                       port,
			Username:                   "macdev",
			Password:                   "mac-pass",
			InstallAuthorizedKey:       keypair.AuthorizedKey,
			ExpectedHostKeyFingerprint: s.hostFP,
			KeepaliveIntervalMs:        intPtr(0),
		}, dial)
		if !res.OK {
			t.Fatalf("expected kbd-interactive ok, got %+v", res)
		}
		defer mgr.closeBridge(res.BridgeID)
		if !res.AuthorizedKeyInstalled || res.AuthorizedKeyError != "" {
			t.Fatalf("expected authorized key installed cleanly, got installed=%v err=%q", res.AuthorizedKeyInstalled, res.AuthorizedKeyError)
		}
		if installedKey != keypair.AuthorizedKey {
			t.Fatalf("installed key mismatch: got %q want %q", installedKey, keypair.AuthorizedKey)
		}
	})

	t.Run("key install failure is non-fatal", func(t *testing.T) {
		keypair := generateHerdrKeypair()
		srvCfg := &ssh.ServerConfig{
			PasswordCallback: func(_ ssh.ConnMetadata, pass []byte) (*ssh.Permissions, error) {
				if string(pass) == "pw" {
					return &ssh.Permissions{}, nil
				}
				return nil, errors.New("denied")
			},
		}
		var s *mockSSHServer
		s = startCustomMockSSHServer(t, srvCfg, func(ch ssh.Channel, command string) {
			if strings.Contains(command, "authorized_keys") {
				_, _ = io.WriteString(ch.Stderr(), "read-only filesystem\n")
				_, _ = ch.SendRequest("exit-status", false, ssh.Marshal(struct{ Status uint32 }{Status: 1}))
				return
			}
			s.serveFramedHc(ch)
		})
		host, port := s.hostPort(t)
		mgr := newHerdrBridgeManager()
		dial := (&net.Dialer{}).DialContext

		res := mgr.open(herdrOpenConfig{
			Host:                       host,
			Port:                       port,
			Username:                   "ro",
			Password:                   "pw",
			InstallAuthorizedKey:       keypair.AuthorizedKey,
			ExpectedHostKeyFingerprint: s.hostFP,
			KeepaliveIntervalMs:        intPtr(0),
		}, dial)
		if !res.OK {
			t.Fatalf("expected non-fatal open ok, got %+v", res)
		}
		defer mgr.closeBridge(res.BridgeID)
		if res.AuthorizedKeyInstalled || !strings.Contains(res.AuthorizedKeyError, "read-only") {
			t.Fatalf("expected install error recorded, got installed=%v err=%q", res.AuthorizedKeyInstalled, res.AuthorizedKeyError)
		}
	})
}
