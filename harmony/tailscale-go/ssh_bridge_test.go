package main

import (
	"bytes"
	"crypto/ed25519"
	"crypto/rand"
	"io"
	"net"
	"strconv"
	"strings"
	"testing"
	"time"

	"golang.org/x/crypto/ssh"
)

func TestSSHGenerateKeypair(t *testing.T) {
	kp := generateSSHKeypair()
	if !kp.OK {
		t.Fatalf("generateSSHKeypair failed: %s", kp.Error)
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

func TestSSHBridgeModeDispatchAndRejection(t *testing.T) {
	kp := generateSSHKeypair()
	authPub, _, _, _, err := ssh.ParseAuthorizedKey([]byte(kp.AuthorizedKey))
	if err != nil {
		t.Fatalf("parse authorized key: %v", err)
	}
	srv := startMockSSHServer(t, authPub, mockSSHModeFramed)
	host, port := srv.hostPort(t)
	mgr := newSSHBridgeManager()
	t.Cleanup(mgr.closeAll)
	dial := (&net.Dialer{Timeout: 3 * time.Second}).DialContext

	t.Run("reject unknown mode", func(t *testing.T) {
		resp := mgr.open(sshOpenConfig{
			Mode:                       "unknown_proto",
			Host:                       host,
			Port:                       port,
			Username:                   "tester",
			PrivateKey:                 kp.PrivateKeyOpenSSH,
			ExpectedHostKeyFingerprint: srv.hostFP,
			KeepaliveIntervalMs:        intPtr(0),
		}, dial)
		if resp.OK || resp.ErrorCode != sshErrorInvalidConfig || !strings.Contains(resp.Error, "unsupported ssh bridge mode") {
			t.Fatalf("expected unsupported mode invalid_config, got %+v", resp)
		}
	})

	t.Run("rex rejects relative socket override", func(t *testing.T) {
		resp := mgr.open(sshOpenConfig{
			Mode:                       "rex",
			Host:                       host,
			Port:                       port,
			Username:                   "tester",
			PrivateKey:                 kp.PrivateKeyOpenSSH,
			RemoteCommand:              "relative/rex.sock",
			ExpectedHostKeyFingerprint: srv.hostFP,
			KeepaliveIntervalMs:        intPtr(0),
		}, dial)
		if resp.OK || resp.ErrorCode != sshErrorInvalidConfig || resp.Mode != "rex" {
			t.Fatalf("expected rex invalid_config for relative socket override, got %+v", resp)
		}
	})

	t.Run("empty mode defaults to herdr", func(t *testing.T) {
		resp := mgr.open(sshOpenConfig{
			Host:                       host,
			Port:                       port,
			Username:                   "tester",
			PrivateKey:                 kp.PrivateKeyOpenSSH,
			ExpectedHostKeyFingerprint: srv.hostFP,
			KeepaliveIntervalMs:        intPtr(0),
		}, dial)
		if !resp.OK || resp.Mode != sshModeHerdr {
			t.Fatalf("expected default mode herdr success, got %+v", resp)
		}
		mgr.closeBridge(resp.BridgeID)
	})

	t.Run("explicit herdr mode succeeds", func(t *testing.T) {
		resp := mgr.open(sshOpenConfig{
			Mode:                       "HERDR",
			Host:                       host,
			Port:                       port,
			Username:                   "tester",
			PrivateKey:                 kp.PrivateKeyOpenSSH,
			ExpectedHostKeyFingerprint: srv.hostFP,
			KeepaliveIntervalMs:        intPtr(0),
		}, dial)
		if !resp.OK || resp.Mode != sshModeHerdr {
			t.Fatalf("expected explicit herdr success, got %+v", resp)
		}
		mgr.closeBridge(resp.BridgeID)
	})
}

func TestSSHBridgeTOFU(t *testing.T) {
	kp := generateSSHKeypair()
	authPub, _, _, _, err := ssh.ParseAuthorizedKey([]byte(kp.AuthorizedKey))
	if err != nil {
		t.Fatalf("parse authorized key: %v", err)
	}
	srv := startMockSSHServer(t, authPub, mockSSHModeFramed)
	host, port := srv.hostPort(t)
	mgr := newSSHBridgeManager()
	t.Cleanup(mgr.closeAll)
	dial := (&net.Dialer{Timeout: 3 * time.Second}).DialContext

	unknown := mgr.open(sshOpenConfig{
		Mode:                 sshModeHerdr,
		Host:                 host,
		Port:                 port,
		Username:             "tester",
		PrivateKey:           kp.PrivateKeyOpenSSH,
		AcceptUnknownHostKey: false,
		KeepaliveIntervalMs:  intPtr(0),
	}, dial)
	if unknown.OK || unknown.ErrorCode != sshErrorHostKeyUnknown || unknown.HostKeyFingerprint != srv.hostFP {
		t.Fatalf("expected host_key_unknown, got %+v", unknown)
	}

	mismatch := mgr.open(sshOpenConfig{
		Mode:                       sshModeHerdr,
		Host:                       host,
		Port:                       port,
		Username:                   "tester",
		PrivateKey:                 kp.PrivateKeyOpenSSH,
		ExpectedHostKeyFingerprint: "SHA256:mismatch00000000000000000000000000000000000",
		KeepaliveIntervalMs:        intPtr(0),
	}, dial)
	if mismatch.OK || mismatch.ErrorCode != sshErrorHostKeyMismatch || mismatch.HostKeyFingerprint != srv.hostFP {
		t.Fatalf("expected host_key_mismatch, got %+v", mismatch)
	}
}

func TestSSHBridgeHerdrHandshakeTimeoutSendsSignal(t *testing.T) {
	kp := generateSSHKeypair()
	authPub, _, _, _, err := ssh.ParseAuthorizedKey([]byte(kp.AuthorizedKey))
	if err != nil {
		t.Fatalf("parse authorized key: %v", err)
	}
	_, hostPriv, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		t.Fatalf("generate host key: %v", err)
	}
	hostSigner, err := ssh.NewSignerFromKey(hostPriv)
	if err != nil {
		t.Fatalf("host signer: %v", err)
	}
	authBytes := authPub.Marshal()
	srvCfg := &ssh.ServerConfig{
		PublicKeyCallback: func(_ ssh.ConnMetadata, key ssh.PublicKey) (*ssh.Permissions, error) {
			if bytes.Equal(key.Marshal(), authBytes) {
				return &ssh.Permissions{}, nil
			}
			return nil, io.EOF
		},
	}
	srvCfg.AddHostKey(hostSigner)
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen: %v", err)
	}
	defer ln.Close()

	signalCh := make(chan string, 1)
	done := make(chan struct{})
	go func() {
		defer close(done)
		raw, err := ln.Accept()
		if err != nil {
			return
		}
		defer raw.Close()
		sshConn, chans, reqs, err := ssh.NewServerConn(raw, srvCfg)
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
				continue
			}
			go func() {
				defer ch.Close()
				for req := range chReqs {
					switch req.Type {
					case "exec":
						if req.WantReply {
							_ = req.Reply(true, nil)
						}
						// Intentionally stall without replying to hello or exiting.
					case "signal":
						var msg struct {
							Signal string
						}
						if err := ssh.Unmarshal(req.Payload, &msg); err == nil {
							select {
							case signalCh <- msg.Signal:
							default:
							}
						}
						if req.WantReply {
							_ = req.Reply(true, nil)
						}
						return
					default:
						if req.WantReply {
							_ = req.Reply(false, nil)
						}
					}
				}
			}()
		}
	}()

	host, portStr, err := net.SplitHostPort(ln.Addr().String())
	if err != nil {
		t.Fatalf("split addr: %v", err)
	}
	port, err := strconv.Atoi(portStr)
	if err != nil {
		t.Fatalf("parse port: %v", err)
	}

	mgr := newSSHBridgeManager()
	t.Cleanup(mgr.closeAll)
	resp := mgr.open(sshOpenConfig{
		Mode:                       sshModeHerdr,
		Host:                       host,
		Port:                       port,
		Username:                   "tester",
		PrivateKey:                 kp.PrivateKeyOpenSSH,
		ExpectedHostKeyFingerprint: ssh.FingerprintSHA256(hostSigner.PublicKey()),
		DialTimeoutMs:              200,
		KeepaliveIntervalMs:        intPtr(0),
	}, (&net.Dialer{Timeout: 3 * time.Second}).DialContext)
	if resp.OK {
		t.Fatalf("expected handshake timeout failure, got success: %+v", resp)
	}
	if resp.ErrorCode != herdrErrorHandshakeFailed {
		t.Fatalf("expected errorCode=%q, got %+v", herdrErrorHandshakeFailed, resp)
	}
	if !strings.Contains(resp.Error, "herdr hello handshake timed out") {
		t.Fatalf("expected timeout hint in error, got %q", resp.Error)
	}

	select {
	case sig := <-signalCh:
		if sig != string(ssh.SIGKILL) {
			t.Fatalf("expected signal %q, got %q", ssh.SIGKILL, sig)
		}
	case <-time.After(2 * time.Second):
		t.Fatalf("expected ssh.SIGKILL signal request on stalled handshake cleanup")
	}
	_ = ln.Close()
	<-done
}
