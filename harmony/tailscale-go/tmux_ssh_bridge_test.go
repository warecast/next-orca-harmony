package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os/exec"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
	"golang.org/x/crypto/ssh"
)

func startMockTmuxSSHServer(t *testing.T, authorizedKey ssh.PublicKey, missing bool) *mockSSHServer {
	t.Helper()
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
	return startCustomMockSSHServer(t, srvCfg, func(ch ssh.Channel, command string) {
		if missing {
			_, _ = io.WriteString(ch.Stderr(), "sh: tmux: command not found\n")
			_, _ = ch.SendRequest("exit-status", false, ssh.Marshal(struct{ Status uint32 }{Status: 127}))
			return
		}
		if !strings.Contains(command, "tmux -C") {
			_, _ = io.WriteString(ch.Stderr(), "expected tmux -C command\n")
			_, _ = ch.SendRequest("exit-status", false, ssh.Marshal(struct{ Status uint32 }{Status: 2}))
			return
		}
		// Emit initial tmux -C startup block (flags == 0) + %session-changed.
		_, _ = io.WriteString(ch, "%begin 1700000000 1 0\n%end 1700000000 1 0\n%session-changed $0 work\n")
		br := bufio.NewReader(ch)
		seq := 2
		for {
			line, err := readTmuxControlLine(br, tmuxMaxLineBytes)
			if err != nil {
				return
			}
			cmd := strings.TrimSpace(line)
			switch {
			case strings.HasPrefix(cmd, "list-sessions"):
				_, _ = io.WriteString(ch, fmt.Sprintf("%%begin 1700000000 %d 1\n$0\twork\t1\t1\n%%end 1700000000 %d 1\n", seq, seq))
			case strings.HasPrefix(cmd, "list-panes"):
				_, _ = io.WriteString(ch, fmt.Sprintf("%%begin 1700000000 %d 1\n$0\t@0\t%%0\t1\thost\tbash\t/tmp\t80\t24\t0\t0\t1\n%%end 1700000000 %d 1\n", seq, seq))
			case strings.HasPrefix(cmd, "send-keys -H"):
				_, _ = io.WriteString(ch, fmt.Sprintf("%%begin 1700000000 %d 1\n%%end 1700000000 %d 1\n", seq, seq))
				_, _ = io.WriteString(ch, "%extended-output %0 0 : ok\\015\\012\n")
			case cmd == "detach-client":
				_, _ = io.WriteString(ch, "%exit\n")
				return
			default:
				_, _ = io.WriteString(ch, fmt.Sprintf("%%begin 1700000000 %d 1\n%%end 1700000000 %d 1\n", seq, seq))
			}
			seq++
		}
	})
}

func TestTmuxHandshakeLargeLineAndExit(t *testing.T) {
	t.Run("handles line larger than 64 KiB", func(t *testing.T) {
		huge := "%output %0 " + strings.Repeat("a", 80*1024) + "\n"
		got, err := readTmuxControlLine(bufio.NewReader(strings.NewReader(huge)), tmuxMaxLineBytes)
		if err != nil {
			t.Fatalf("readTmuxControlLine failed: %v", err)
		}
		if len(got) != len(huge)-1 {
			t.Fatalf("expected length %d, got %d", len(huge)-1, len(got))
		}
	})

	t.Run("rejects line exceeding maxBytes", func(t *testing.T) {
		tooBig := strings.Repeat("x", 1024) + "\n"
		if _, err := readTmuxControlLine(bufio.NewReader(strings.NewReader(tooBig)), 256); !errors.Is(err, errTmuxLineTooLong) {
			t.Fatalf("expected errTmuxLineTooLong, got %v", err)
		}
	})

	t.Run("handshake fails immediately on %exit", func(t *testing.T) {
		br := bufio.NewReader(strings.NewReader("%exit server exited unexpectedly\n"))
		if _, err := performTmuxHandshake(br, 2*time.Second); !errors.Is(err, errTmuxExited) {
			t.Fatalf("expected errTmuxExited, got %v", err)
		}
	})
}

func TestTmuxBridgeEndToEndAndMissing(t *testing.T) {
	kp := generateSSHKeypair()
	authPub, _, _, _, err := ssh.ParseAuthorizedKey([]byte(kp.AuthorizedKey))
	if err != nil {
		t.Fatalf("parse authorized key: %v", err)
	}
	dial := (&net.Dialer{Timeout: 3 * time.Second}).DialContext

	t.Run("tmux_missing on exit 127", func(t *testing.T) {
		srv := startMockTmuxSSHServer(t, authPub, true)
		host, port := srv.hostPort(t)
		mgr := newSSHBridgeManager()
		t.Cleanup(mgr.closeAll)
		resp := mgr.open(sshOpenConfig{
			Mode:                       sshModeTmux,
			Host:                       host,
			Port:                       port,
			Username:                   "tester",
			PrivateKey:                 kp.PrivateKeyOpenSSH,
			ExpectedHostKeyFingerprint: srv.hostFP,
			KeepaliveIntervalMs:        intPtr(0),
		}, dial)
		if resp.OK || resp.ErrorCode != tmuxErrorMissing {
			t.Fatalf("expected tmux_missing, got %+v", resp)
		}
	})

	for _, modeInput := range []string{"tmux", "tmux_cc"} {
		t.Run("e2e_"+modeInput, func(t *testing.T) {
			srv := startMockTmuxSSHServer(t, authPub, false)
			host, port := srv.hostPort(t)
			mgr := newSSHBridgeManager()
			t.Cleanup(mgr.closeAll)
			resp := mgr.open(sshOpenConfig{
				Mode:                       modeInput,
				Host:                       host,
				Port:                       port,
				Username:                   "tester",
				PrivateKey:                 kp.PrivateKeyOpenSSH,
				ExpectedHostKeyFingerprint: srv.hostFP,
				KeepaliveIntervalMs:        intPtr(0),
			}, dial)
			if !resp.OK || resp.Mode != sshModeTmux {
				t.Fatalf("open tmux bridge (%s) failed: %+v", modeInput, resp)
			}
			var hello tmuxHelloResult
			if err := json.Unmarshal(resp.Hello, &hello); err != nil || hello.Protocol != "tmux-control" {
				t.Fatalf("unexpected tmux hello: %s err=%v", resp.Hello, err)
			}

			ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			wsConn, _, err := websocket.Dial(ctx, resp.WSUrl, &websocket.DialOptions{
				HTTPHeader: http.Header{"Authorization": {"Bearer " + resp.WSToken}},
			})
			if err != nil {
				t.Fatalf("dial ws: %v", err)
			}
			defer wsConn.CloseNow()

			// Read %session-changed emitted after initial %begin/%end.
			msgType, first, err := wsConn.Read(ctx)
			if err != nil || msgType != websocket.MessageText || !strings.HasPrefix(string(first), "%session-changed") {
				t.Fatalf("expected %%session-changed, got type=%v body=%q err=%v", msgType, first, err)
			}

			// Round-trip list-sessions.
			if err := wsConn.Write(ctx, websocket.MessageText, []byte("list-sessions")); err != nil {
				t.Fatalf("write list-sessions: %v", err)
			}
			var collected []string
			for {
				_, raw, err := wsConn.Read(ctx)
				if err != nil {
					t.Fatalf("read list-sessions reply: %v", err)
				}
				line := string(raw)
				collected = append(collected, line)
				if strings.HasPrefix(line, "%end ") {
					break
				}
			}
			if !strings.Contains(strings.Join(collected, "\n"), "work") {
				t.Fatalf("expected session 'work' in reply: %v", collected)
			}

			// Round-trip send-keys -H and observe %extended-output.
			if err := wsConn.Write(ctx, websocket.MessageText, []byte("send-keys -H -t %0 6f 6b 0a")); err != nil {
				t.Fatalf("write send-keys: %v", err)
			}
			sawExt := false
			for i := 0; i < 6; i++ {
				_, raw, err := wsConn.Read(ctx)
				if err != nil {
					t.Fatalf("read extended output: %v", err)
				}
				if strings.HasPrefix(string(raw), "%extended-output %0 ") {
					sawExt = true
					break
				}
			}
			if !sawExt {
				t.Fatalf("expected %%extended-output frame")
			}

			mgr.closeBridge(resp.BridgeID)
		})
	}
}

func TestTmuxLiveLocalControlModeSmoke(t *testing.T) {
	tmuxPath, err := exec.LookPath("tmux")
	if err != nil {
		t.Skip("tmux binary not found; skipping live smoke test")
	}
	label := fmt.Sprintf("pp-tmux-%d", time.Now().UnixNano())
	t.Cleanup(func() {
		_ = exec.Command(tmuxPath, "-L", label, "kill-server").Run()
	})
	if out, err := exec.Command(tmuxPath, "-L", label, "new-session", "-d", "-s", "smoke", "-n", "main", "sleep", "10").CombinedOutput(); err != nil {
		t.Fatalf("start isolated tmux session: %v (%s)", err, strings.TrimSpace(string(out)))
	}

	cmd := exec.Command(tmuxPath, "-L", label, "-C", "attach-session", "-t", "smoke")
	stdin, err := cmd.StdinPipe()
	if err != nil {
		t.Fatalf("stdin pipe: %v", err)
	}
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatalf("stdout pipe: %v", err)
	}
	if err := cmd.Start(); err != nil {
		t.Fatalf("start tmux -C: %v", err)
	}
	defer func() {
		_, _ = io.WriteString(stdin, "detach-client\n")
		_ = stdin.Close()
		_ = cmd.Wait()
	}()

	br := bufio.NewReader(stdout)
	helloRaw, err := performTmuxHandshake(br, 5*time.Second)
	if err != nil {
		t.Fatalf("live tmux handshake failed: %v", err)
	}
	t.Logf("live tmux hello: %s", string(helloRaw))

	if _, err := io.WriteString(stdin, "list-sessions -F '#{session_name}'\n"); err != nil {
		t.Fatalf("write list-sessions: %v", err)
	}
	sawSmoke := false
	for i := 0; i < 20; i++ {
		line, err := readTmuxControlLine(br, tmuxMaxLineBytes)
		if err != nil {
			t.Fatalf("read control line: %v", err)
		}
		if strings.TrimSpace(line) == "smoke" {
			sawSmoke = true
		}
		if strings.HasPrefix(line, "%end ") && sawSmoke {
			break
		}
	}
	if !sawSmoke {
		t.Fatalf("expected live tmux session 'smoke' in list-sessions reply")
	}
}
