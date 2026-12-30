package main

import (
	"bytes"
	"net"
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
