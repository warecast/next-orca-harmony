package main

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"net"
	"strings"
	"testing"
	"time"

	"golang.org/x/crypto/ssh"
)

func TestIsSafeGitRef(t *testing.T) {
	valid := []string{
		"main",
		"master",
		"HEAD",
		"origin/main",
		"feature/pr-view",
		"release_2026.12",
		"v1.2.3+build1",
		"refs/heads/main",
	}
	for _, ref := range valid {
		if !isSafeGitRef(ref) {
			t.Fatalf("expected valid ref %q to pass", ref)
		}
	}

	invalid := []string{
		"",
		"   ",
		"-u",
		"--upload-pack=sh",
		"--exec=id",
		"main;id",
		"main&&id",
		"main|cat",
		"main$(id)",
		"main`id`",
		"main'foo",
		`main"foo`,
		"main\nid",
		"main\x00id",
		"main foo",
		"main..HEAD",
		"HEAD@{0}",
		"HEAD~1",
		"HEAD^",
		"/refs/heads/main",
		"main/",
		".hidden",
		"branch.lock",
		"a//b",
		"a/.b",
		strings.Repeat("a", maxGitReadRefLen+1),
	}
	for _, ref := range invalid {
		if isSafeGitRef(ref) {
			t.Fatalf("expected unsafe ref %q to be rejected", ref)
		}
	}
}

func TestBuildSafeGitSSHCommandAllowlist(t *testing.T) {
	oidA := strings.Repeat("a", 40)
	oidB := strings.Repeat("b", 40)

	allowed := [][]string{
		{"status", "--porcelain=v2", "--branch"},
		{"git", "status", "--porcelain=v2", "--branch"},
		{"diff", "--cached", "--", "src/app.ts"},
		{"diff", "--numstat", "-M", "main...HEAD"},
		{"diff", oidA, oidB, "--", "src/old.ts", "src/new.ts"},
		{"log", "--format=%x1e%H%x1f%h%x1f%P%x1f%s%x1f%an%x1f%at", "--shortstat", "-n21", "--skip=0"},
		{"branch"},
		{"branch", "--list", "--all"},
		{"for-each-ref", "--format=%(refname:short)", "refs/heads"},
		{"remote", "get-url", "origin"},
		{"rev-parse", "--show-toplevel"},
		{"rev-parse", "HEAD"},
		{"rev-parse", "origin/main"},
		{"merge-base", "origin/main", "HEAD"},
		{"diff-tree", "--no-commit-id", "--numstat", "-M", "-r", oidA},
		{"show", "--format=", oidA, "--", "src/app.ts"},
	}
	for _, args := range allowed {
		cmd, err := buildSafeGitSSHCommand("/tmp/my repo", args)
		if err != nil {
			t.Fatalf("expected allowed args %v to succeed, got %v", args, err)
		}
		if !strings.HasPrefix(cmd, "cd -- '/tmp/my repo' && GIT_PAGER=cat GIT_TERMINAL_PROMPT=0 git --no-pager ") {
			t.Fatalf("unexpected wrapped command: %s", cmd)
		}
	}

	disallowed := []struct {
		name string
		cwd  string
		args []string
	}{
		{"empty cwd", "", []string{"status", "--porcelain=v2", "--branch"}},
		{"relative cwd", "repo", []string{"status", "--porcelain=v2", "--branch"}},
		{"newline cwd", "/tmp/a\nb", []string{"status", "--porcelain=v2", "--branch"}},
		{"push", "/tmp/r", []string{"push", "origin", "main"}},
		{"commit", "/tmp/r", []string{"commit", "-m", "hi"}},
		{"config", "/tmp/r", []string{"config", "--list"}},
		{"checkout", "/tmp/r", []string{"checkout", "main"}},
		{"branch create", "/tmp/r", []string{"branch", "evil"}},
		{"branch delete", "/tmp/r", []string{"branch", "-D", "main"}},
		{"remote non-origin", "/tmp/r", []string{"remote", "get-url", "upstream"}},
		{"remote set-url", "/tmp/r", []string{"remote", "set-url", "origin", "https://evil"}},
		{"diff output flag", "/tmp/r", []string{"diff", "--output=/tmp/x"}},
		{"diff ext-diff flag", "/tmp/r", []string{"diff", "--ext-diff"}},
		{"diff ref injection", "/tmp/r", []string{"diff", "--numstat", "-M", "main;id...HEAD"}},
		{"diff dash path", "/tmp/r", []string{"diff", "--", "-u"}},
		{"diff traversal path", "/tmp/r", []string{"diff", "--", "../secret"}},
		{"log exec format", "/tmp/r", []string{"log", "--format=$(id)", "-n5"}},
		{"log huge limit", "/tmp/r", []string{"log", "-n99999"}},
		{"status extra flag", "/tmp/r", []string{"status", "--ignored"}},
		{"rev-parse flag injection", "/tmp/r", []string{"rev-parse", "--git-dir"}},
		{"rev-parse shell injection", "/tmp/r", []string{"rev-parse", "main$(id)"}},
		{"show short oid", "/tmp/r", []string{"show", "--format=", "abc1234", "--", "a.ts"}},
		{"arg newline", "/tmp/r", []string{"rev-parse", "main\nfoo"}},
	}
	for _, tc := range disallowed {
		if _, err := buildSafeGitSSHCommand(tc.cwd, tc.args); err == nil {
			t.Fatalf("case %s: expected error for args=%v", tc.name, tc.args)
		}
	}
}

func startMockGitExecSSHServer(t *testing.T, handler func(cmd string, ch ssh.Channel) uint32) (*mockSSHServer, *ssh.Client) {
	t.Helper()
	kp := generateSSHKeypair()
	signer, err := ssh.ParsePrivateKey([]byte(kp.PrivateKeyOpenSSH))
	if err != nil {
		t.Fatalf("parse client key: %v", err)
	}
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
	hostFP := ssh.FingerprintSHA256(hostSigner.PublicKey())

	srvCfg := &ssh.ServerConfig{
		PublicKeyCallback: func(_ ssh.ConnMetadata, key ssh.PublicKey) (*ssh.Permissions, error) {
			if bytes.Equal(key.Marshal(), authPub.Marshal()) {
				return &ssh.Permissions{}, nil
			}
			return nil, ssh.ErrNoAuth
		},
	}
	srvCfg.AddHostKey(hostSigner)

	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen: %v", err)
	}
	srv := &mockSSHServer{
		addr:     ln.Addr().String(),
		hostFP:   hostFP,
		listener: ln,
		cfg:      srvCfg,
		done:     make(chan struct{}),
	}
	go func() {
		defer close(srv.done)
		for {
			conn, aErr := ln.Accept()
			if aErr != nil {
				return
			}
			go func(c net.Conn) {
				defer c.Close()
				sshConn, chans, reqs, sErr := ssh.NewServerConn(c, srvCfg)
				if sErr != nil {
					return
				}
				defer sshConn.Close()
				go ssh.DiscardRequests(reqs)
				for newChan := range chans {
					if newChan.ChannelType() != "session" {
						_ = newChan.Reject(ssh.UnknownChannelType, "unsupported")
						continue
					}
					ch, chReqs, chErr := newChan.Accept()
					if chErr != nil {
						continue
					}
					go func(channel ssh.Channel, requests <-chan *ssh.Request) {
						defer channel.Close()
						for req := range requests {
							if req.Type == "exec" && len(req.Payload) >= 4 {
								cmdLen := int(req.Payload[0])<<24 | int(req.Payload[1])<<16 | int(req.Payload[2])<<8 | int(req.Payload[3])
								cmd := ""
								if 4+cmdLen <= len(req.Payload) {
									cmd = string(req.Payload[4 : 4+cmdLen])
								}
								_ = req.Reply(true, nil)
								status := handler(cmd, channel)
								exitPayload := []byte{byte(status >> 24), byte(status >> 16), byte(status >> 8), byte(status)}
								_, _ = channel.SendRequest("exit-status", false, exitPayload)
								return
							}
							if req.WantReply {
								_ = req.Reply(false, nil)
							}
						}
					}(ch, chReqs)
				}
			}(conn)
		}
	}()
	t.Cleanup(func() {
		_ = ln.Close()
		<-srv.done
	})

	client, err := ssh.Dial("tcp", srv.addr, &ssh.ClientConfig{
		User:            "tester",
		Auth:            []ssh.AuthMethod{ssh.PublicKeys(signer)},
		HostKeyCallback: ssh.FixedHostKey(hostSigner.PublicKey()),
		Timeout:         3 * time.Second,
	})
	if err != nil {
		t.Fatalf("ssh dial: %v", err)
	}
	t.Cleanup(func() { _ = client.Close() })
	return srv, client
}

func TestSSHBridgeGitReadIntegration(t *testing.T) {
	t.Run("executes allowlisted command and returns stdout", func(t *testing.T) {
		var seenCmd string
		_, client := startMockGitExecSSHServer(t, func(cmd string, ch ssh.Channel) uint32 {
			seenCmd = cmd
			_, _ = ch.Write([]byte("# branch.head main\n"))
			return 0
		})
		mgr := newSSHBridgeManager()
		entry := &sshBridgeEntry{id: "tmux-1", sshClient: client}
		entry.ctx, entry.cancel = context.WithCancel(context.Background())
		t.Cleanup(entry.cancel)
		mgr.bridges[entry.id] = entry

		resp := mgr.gitRead(sshGitReadRequest{
			BridgeID: entry.id,
			Cwd:      "/home/dev/repo",
			Args:     []string{"status", "--porcelain=v2", "--branch"},
		})
		if !resp.OK || resp.ExitCode != 0 || resp.Stdout != "# branch.head main\n" {
			t.Fatalf("unexpected gitRead response: %+v", resp)
		}
		if !strings.Contains(seenCmd, "'status' '--porcelain=v2' '--branch'") {
			t.Fatalf("expected quoted allowlisted args, got %q", seenCmd)
		}
	})

	t.Run("rejects disallowed command before hitting ssh", func(t *testing.T) {
		mgr := newSSHBridgeManager()
		resp := mgr.gitRead(sshGitReadRequest{
			BridgeID: "missing-bridge",
			Cwd:      "/tmp/repo",
			Args:     []string{"push", "origin", "main"},
		})
		if resp.OK || resp.ErrorCode != gitReadErrorDisallowed {
			t.Fatalf("expected command_not_allowed, got %+v", resp)
		}
	})

	t.Run("truncates oversized stdout", func(t *testing.T) {
		_, client := startMockGitExecSSHServer(t, func(_ string, ch ssh.Channel) uint32 {
			chunk := bytes.Repeat([]byte("A"), 2048)
			for i := 0; i < 8; i++ {
				if _, err := ch.Write(chunk); err != nil {
					return 0
				}
			}
			return 0
		})
		mgr := newSSHBridgeManager()
		entry := &sshBridgeEntry{id: "tmux-2", sshClient: client}
		entry.ctx, entry.cancel = context.WithCancel(context.Background())
		t.Cleanup(entry.cancel)
		mgr.bridges[entry.id] = entry

		resp := mgr.gitRead(sshGitReadRequest{
			BridgeID:       entry.id,
			Cwd:            "/tmp/repo",
			Args:           []string{"diff"},
			MaxOutputBytes: 1024,
		})
		if !resp.OK || !resp.Truncated || len(resp.Stdout) != 1024 {
			t.Fatalf("expected truncated 1024-byte response, got ok=%v trunc=%v len=%d err=%s", resp.OK, resp.Truncated, len(resp.Stdout), resp.Error)
		}
	})

	t.Run("enforces timeout", func(t *testing.T) {
		_, client := startMockGitExecSSHServer(t, func(_ string, _ ssh.Channel) uint32 {
			time.Sleep(500 * time.Millisecond)
			return 0
		})
		mgr := newSSHBridgeManager()
		entry := &sshBridgeEntry{id: "tmux-3", sshClient: client}
		entry.ctx, entry.cancel = context.WithCancel(context.Background())
		t.Cleanup(entry.cancel)
		mgr.bridges[entry.id] = entry

		resp := mgr.gitRead(sshGitReadRequest{
			BridgeID:  entry.id,
			Cwd:       "/tmp/repo",
			Args:      []string{"status", "--porcelain=v2", "--branch"},
			TimeoutMs: 80,
		})
		if resp.OK || resp.ErrorCode != gitReadErrorTimeout {
			t.Fatalf("expected timeout error, got %+v", resp)
		}
	})
}
