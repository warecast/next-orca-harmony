package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/coder/websocket"
	"golang.org/x/crypto/ssh"
)

type ptyWindowChange struct {
	cols uint32
	rows uint32
}

func startMockPtySSHServer(t *testing.T, authorizedKey ssh.PublicKey) (*mockSSHServer, *ptyWindowChange, *sync.Mutex) {
	t.Helper()
	var authBytes []byte
	if authorizedKey != nil {
		authBytes = authorizedKey.Marshal()
	}
	signer, err := ssh.ParsePrivateKey([]byte(generateSSHKeypair().PrivateKeyOpenSSH))
	if err != nil {
		t.Fatalf("generate host signer: %v", err)
	}
	srvCfg := &ssh.ServerConfig{
		PublicKeyCallback: func(_ ssh.ConnMetadata, key ssh.PublicKey) (*ssh.Permissions, error) {
			if len(authBytes) > 0 && bytes.Equal(key.Marshal(), authBytes) {
				return &ssh.Permissions{}, nil
			}
			return nil, errors.New("public key rejected")
		},
	}
	srvCfg.AddHostKey(signer)

	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen mock pty ssh: %v", err)
	}
	srv := &mockSSHServer{
		addr:     ln.Addr().String(),
		listener: ln,
		hostFP:   ssh.FingerprintSHA256(signer.PublicKey()),
	}

	var mu sync.Mutex
	lastWin := &ptyWindowChange{}

	go func() {
		for {
			conn, err := ln.Accept()
			if err != nil {
				return
			}
			go func(c net.Conn) {
				defer c.Close()
				sshConn, chans, reqs, err := ssh.NewServerConn(c, srvCfg)
				if err != nil {
					return
				}
				defer sshConn.Close()
				go ssh.DiscardRequests(reqs)
				for newChan := range chans {
					if newChan.ChannelType() != "session" {
						_ = newChan.Reject(ssh.UnknownChannelType, "unsupported")
						continue
					}
					ch, chReqs, err := newChan.Accept()
					if err != nil {
						return
					}
					go func() {
						defer ch.Close()
						gotPty := false
						started := false
						for req := range chReqs {
							switch req.Type {
							case "pty-req":
								gotPty = true
								if req.WantReply {
									_ = req.Reply(true, nil)
								}
							case "window-change":
								if len(req.Payload) >= 8 {
									mu.Lock()
									lastWin.cols = binary.BigEndian.Uint32(req.Payload[0:4])
									lastWin.rows = binary.BigEndian.Uint32(req.Payload[4:8])
									mu.Unlock()
								}
								if req.WantReply {
									_ = req.Reply(true, nil)
								}
							case "shell", "exec":
								if req.WantReply {
									_ = req.Reply(gotPty, nil)
								}
								if !gotPty || started {
									continue
								}
								started = true
								go func() {
									_, _ = io.WriteString(ch, "PTY_READY\r\n")
									buf := make([]byte, 1024)
									for {
										n, readErr := ch.Read(buf)
										if n > 0 {
											text := string(buf[:n])
											_, _ = ch.Write([]byte("ECHO:" + text))
											if strings.Contains(text, "__EXIT__") {
												_ = ch.Close()
												return
											}
										}
										if readErr != nil {
											return
										}
									}
								}()
							default:
								if req.WantReply {
									_ = req.Reply(false, nil)
								}
							}
						}
					}()
				}
			}(conn)
		}
	}()
	t.Cleanup(func() { _ = ln.Close() })
	return srv, lastWin, &mu
}

func TestClampPtyDimsAndLookupMode(t *testing.T) {
	c, r := clampPtyDims(0, 0)
	if c != 80 || r != 24 {
		t.Fatalf("expected default 80x24, got %dx%d", c, r)
	}
	c, r = clampPtyDims(5, 2)
	if c != ptyMinCols || r != ptyMinRows {
		t.Fatalf("expected min %dx%d, got %dx%d", ptyMinCols, ptyMinRows, c, r)
	}
	c, r = clampPtyDims(999, 999)
	if c != ptyMaxCols || r != ptyMaxRows {
		t.Fatalf("expected max %dx%d, got %dx%d", ptyMaxCols, ptyMaxRows, c, r)
	}

	mgr := newSSHBridgeManager()
	for _, raw := range []string{"pty", "PTY", "ssh", "SSH"} {
		h, name := mgr.lookupMode(raw)
		if h == nil || name != sshModePty {
			t.Fatalf("expected lookupMode(%q) -> pty handler, got name=%q handler=%v", raw, name, h)
		}
	}
}

func TestPtyBridgeEndToEnd(t *testing.T) {
	kp := generateSSHKeypair()
	authPub, _, _, _, err := ssh.ParseAuthorizedKey([]byte(kp.AuthorizedKey))
	if err != nil {
		t.Fatalf("parse authorized key: %v", err)
	}
	srv, lastWin, winMu := startMockPtySSHServer(t, authPub)
	host, port := srv.hostPort(t)
	mgr := newSSHBridgeManager()
	t.Cleanup(mgr.closeAll)
	dial := (&net.Dialer{Timeout: 3 * time.Second}).DialContext

	resp := mgr.open(sshOpenConfig{
		Mode:                       "ssh",
		Host:                       host,
		Port:                       port,
		Username:                   "tester",
		PrivateKey:                 kp.PrivateKeyOpenSSH,
		ExpectedHostKeyFingerprint: srv.hostFP,
		KeepaliveIntervalMs:        intPtr(0),
		Cols:                       100,
		Rows:                       30,
	}, dial)
	if !resp.OK || resp.Mode != sshModePty {
		t.Fatalf("expected pty bridge open ok, got %+v", resp)
	}
	t.Cleanup(func() { mgr.closeBridge(resp.BridgeID) })

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	headers := http.Header{}
	headers.Set("Authorization", "Bearer "+resp.WSToken)
	wsConn, _, err := websocket.Dial(ctx, resp.WSUrl, &websocket.DialOptions{HTTPHeader: headers})
	if err != nil {
		t.Fatalf("dial ws: %v", err)
	}
	defer wsConn.Close(websocket.StatusNormalClosure, "done")

	// Read initial PTY banner.
	msgType, data, err := wsConn.Read(ctx)
	if err != nil || msgType != websocket.MessageBinary || !strings.Contains(string(data), "PTY_READY") {
		t.Fatalf("expected binary PTY_READY, got type=%v data=%q err=%v", msgType, string(data), err)
	}

	// Send JSON resize control and confirm server receives clamped window-change.
	resizeBytes, _ := json.Marshal(ptyControlMessage{Type: "resize", Cols: 132, Rows: 40})
	if err := wsConn.Write(ctx, websocket.MessageText, resizeBytes); err != nil {
		t.Fatalf("write resize: %v", err)
	}
	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		winMu.Lock()
		gotC, gotR := lastWin.cols, lastWin.rows
		winMu.Unlock()
		if gotC == 132 && gotR == 40 {
			break
		}
		time.Sleep(15 * time.Millisecond)
	}
	winMu.Lock()
	if lastWin.cols != 132 || lastWin.rows != 40 {
		winMu.Unlock()
		t.Fatalf("expected window-change 132x40, got %dx%d", lastWin.cols, lastWin.rows)
	}
	winMu.Unlock()

	// Send binary input and confirm echo.
	if err := wsConn.Write(ctx, websocket.MessageBinary, []byte("hello")); err != nil {
		t.Fatalf("write binary: %v", err)
	}
	_, echo1, err := wsConn.Read(ctx)
	if err != nil || string(echo1) != "ECHO:hello" {
		t.Fatalf("expected ECHO:hello, got %q err=%v", string(echo1), err)
	}

	// Send JSON input with __EXIT__ trigger and expect exit text frame.
	exitInput, _ := json.Marshal(ptyControlMessage{Type: "input", Data: "__EXIT__"})
	if err := wsConn.Write(ctx, websocket.MessageText, exitInput); err != nil {
		t.Fatalf("write exit input: %v", err)
	}
	sawExit := false
	for !sawExit {
		mt, payload, readErr := wsConn.Read(ctx)
		if readErr != nil {
			t.Fatalf("read waiting for exit frame: %v", readErr)
		}
		if mt == websocket.MessageText && strings.Contains(string(payload), `"type":"exit"`) {
			sawExit = true
		}
	}
}
