package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"strings"
	"sync"
	"time"

	"github.com/coder/websocket"
	"golang.org/x/crypto/ssh"
)

const (
	sshModeTmux              = "tmux"
	sshModeTmuxCC            = "tmux_cc"
	tmuxErrorMissing         = "tmux_missing"
	defaultTmuxRemoteCommand = `PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH" exec tmux -C new-session -A`
	tmuxMaxLineBytes         = 4 * 1024 * 1024
)

var (
	errTmuxLineTooLong = errors.New("tmux control line exceeds max length")
	errTmuxExited      = errors.New("tmux control mode exited during handshake")
	errTmuxNullByte    = errors.New("tmux control command contains NUL byte")
)

type tmuxHelloResult struct {
	Protocol       string `json:"protocol"`
	InitialSession string `json:"initialSession,omitempty"`
}

func isTmuxMissingFailure(waitErr error, stderr string) bool {
	var exitErr *ssh.ExitError
	if errors.As(waitErr, &exitErr) && exitErr.ExitStatus() == 127 {
		return true
	}
	lower := strings.ToLower(stderr)
	return strings.Contains(lower, "not found") || strings.Contains(lower, "no such file")
}

// readTmuxControlLine reads a single LF-terminated line up to maxBytes without
// bufio.Scanner's 64 KiB cap, stripping trailing CR/LF.
func readTmuxControlLine(r *bufio.Reader, maxBytes int) (string, error) {
	var buf []byte
	for {
		frag, err := r.ReadSlice('\n')
		if errors.Is(err, bufio.ErrBufferFull) {
			if len(buf)+len(frag) > maxBytes {
				return "", errTmuxLineTooLong
			}
			buf = append(buf, frag...)
			continue
		}
		if len(frag) > 0 {
			if len(buf)+len(frag) > maxBytes {
				return "", errTmuxLineTooLong
			}
			buf = append(buf, frag...)
		}
		if err != nil {
			if errors.Is(err, io.EOF) && len(buf) > 0 {
				return strings.TrimRight(string(buf), "\r\n"), nil
			}
			return "", err
		}
		return strings.TrimRight(string(buf), "\r\n"), nil
	}
}

func performTmuxHandshake(bufStdout *bufio.Reader, timeout time.Duration) (json.RawMessage, error) {
	type handshakeOutcome struct {
		raw json.RawMessage
		err error
	}
	ch := make(chan handshakeOutcome, 1)
	go func() {
		inBegin := false
		initialSession := ""
		for {
			line, err := readTmuxControlLine(bufStdout, tmuxMaxLineBytes)
			if err != nil {
				ch <- handshakeOutcome{err: err}
				return
			}
			trimmed := strings.TrimSpace(line)
			if strings.HasPrefix(trimmed, "%exit") {
				ch <- handshakeOutcome{err: errTmuxExited}
				return
			}
			if strings.HasPrefix(trimmed, "%begin ") {
				inBegin = true
				continue
			}
			if strings.HasPrefix(trimmed, "%end ") || strings.HasPrefix(trimmed, "%error ") {
				if inBegin {
					inBegin = false
					payload, marshalErr := json.Marshal(tmuxHelloResult{
						Protocol:       "tmux-control",
						InitialSession: initialSession,
					})
					ch <- handshakeOutcome{raw: payload, err: marshalErr}
					return
				}
				continue
			}
			if strings.HasPrefix(trimmed, "%session-changed ") || strings.HasPrefix(trimmed, "%sessions-changed") {
				initialSession = trimmed
				payload, marshalErr := json.Marshal(tmuxHelloResult{
					Protocol:       "tmux-control",
					InitialSession: initialSession,
				})
				ch <- handshakeOutcome{raw: payload, err: marshalErr}
				return
			}
		}
	}()

	timer := time.NewTimer(timeout)
	defer timer.Stop()
	select {
	case res := <-ch:
		return res.raw, res.err
	case <-timer.C:
		return nil, errors.New("tmux control handshake timeout")
	}
}

type tmuxModeHandler struct{}

func (tmuxModeHandler) name() string {
	return sshModeTmux
}

func (tmuxModeHandler) defaultRemoteCommand() string {
	return defaultTmuxRemoteCommand
}

func (tmuxModeHandler) handshake(_ io.WriteCloser, bufStdout *bufio.Reader, timeout time.Duration) (json.RawMessage, error) {
	return performTmuxHandshake(bufStdout, timeout)
}

func (tmuxModeHandler) classifyHandshakeFailure(err error, waitErr error, stderrText string) (string, string) {
	if isTmuxMissingFailure(waitErr, stderrText) {
		msg := "tmux not found on remote host"
		if stderrText != "" {
			msg = stderrText
		}
		return tmuxErrorMissing, msg
	}
	msg := err.Error()
	if stderrText != "" {
		msg = msg + ": " + stderrText
	}
	return sshErrorHandshakeFailed, msg
}

func (tmuxModeHandler) wsReadLimit() int64 {
	return tmuxMaxLineBytes
}

func (tmuxModeHandler) serveWS(wsConn *websocket.Conn, entry *sshBridgeEntry) {
	var wg sync.WaitGroup
	wg.Add(2)

	// Pump 1: SSH stdout (tmux -C control lines) -> WebSocket text messages.
	go func() {
		defer wg.Done()
		defer entry.close()
		for {
			line, err := readTmuxControlLine(entry.bufStdout, tmuxMaxLineBytes)
			if err != nil {
				return
			}
			if err := wsConn.Write(entry.ctx, websocket.MessageText, []byte(line)); err != nil {
				return
			}
		}
	}()

	// Pump 2: WebSocket text messages -> SSH stdin (tmux commands).
	go func() {
		defer wg.Done()
		defer entry.close()
		for {
			msgType, data, err := wsConn.Read(entry.ctx)
			if err != nil {
				return
			}
			if msgType != websocket.MessageText {
				_ = wsConn.Close(websocket.StatusUnsupportedData, "text frames required")
				return
			}
			if bytes.IndexByte(data, 0) >= 0 {
				_ = wsConn.Close(websocket.StatusPolicyViolation, errTmuxNullByte.Error())
				return
			}
			if len(data) == 0 {
				continue
			}
			if data[len(data)-1] != '\n' {
				out := make([]byte, len(data)+1)
				copy(out, data)
				out[len(data)] = '\n'
				data = out
			}
			if err := entry.writeStdinFull(data); err != nil {
				return
			}
		}
	}()

	wg.Wait()
}
