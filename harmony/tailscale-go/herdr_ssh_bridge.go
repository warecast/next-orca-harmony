package main

import (
	"bufio"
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
	defaultHerdrRemoteCommand = `PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH" exec hc connect`

	herdrErrorInvalidConfig   = sshErrorInvalidConfig
	herdrErrorTailscaleNotRun = sshErrorTailscaleNotRun
	herdrErrorDialFailed      = sshErrorDialFailed
	herdrErrorHostKeyUnknown  = sshErrorHostKeyUnknown
	herdrErrorHostKeyMismatch = sshErrorHostKeyMismatch
	herdrErrorAuthFailed      = sshErrorAuthFailed
	herdrErrorHcMissing       = "hc_missing"
	herdrErrorHandshakeFailed = sshErrorHandshakeFailed
)

// Backward-compatible aliases kept for existing Herdr callers and tests.
type herdrKeypairResponse = sshKeypairResponse
type herdrOpenConfig = sshOpenConfig
type herdrBridgeResponse = sshBridgeResponse
type herdrBridgeManager = sshBridgeManager

func generateHerdrKeypair() herdrKeypairResponse {
	return generateSSHKeypair()
}

func newHerdrBridgeManager() *herdrBridgeManager {
	return newSSHBridgeManager()
}

func isHcMissingFailure(waitErr error, stderr string) bool {
	var exitErr *ssh.ExitError
	if errors.As(waitErr, &exitErr) && exitErr.ExitStatus() == 127 {
		return true
	}
	lower := strings.ToLower(stderr)
	return strings.Contains(lower, "not found") || strings.Contains(lower, "no such file")
}

type herdrModeHandler struct{}

func (herdrModeHandler) name() string {
	return sshModeHerdr
}

func (herdrModeHandler) defaultRemoteCommand() string {
	return defaultHerdrRemoteCommand
}

func (herdrModeHandler) handshake(stdin io.WriteCloser, bufStdout *bufio.Reader, timeout time.Duration) (json.RawMessage, error) {
	return performHerdrHello(stdin, bufStdout, timeout)
}

func (herdrModeHandler) classifyHandshakeFailure(err error, waitErr error, stderrText string) (string, string) {
	if isHcMissingFailure(waitErr, stderrText) {
		msg := "hc not found on remote host"
		if stderrText != "" {
			msg = stderrText
		}
		return herdrErrorHcMissing, msg
	}
	msg := err.Error()
	if stderrText != "" {
		msg = msg + ": " + stderrText
	}
	return herdrErrorHandshakeFailed, msg
}

func (herdrModeHandler) wsReadLimit() int64 {
	return int64(herdrFrameHeaderBytes + herdrMaxPayloadBytes)
}

func (herdrModeHandler) serveWS(wsConn *websocket.Conn, entry *sshBridgeEntry) {
	var wg sync.WaitGroup
	wg.Add(2)

	// Pump 1: SSH stdout (buffered herdr frames) -> WebSocket binary messages.
	go func() {
		defer wg.Done()
		defer entry.close()
		for {
			frame, err := readHerdrFrame(entry.bufStdout)
			if err != nil {
				return
			}
			if err := wsConn.Write(entry.ctx, websocket.MessageBinary, frame); err != nil {
				return
			}
		}
	}()

	// Pump 2: WebSocket binary messages -> validated herdr frames -> SSH stdin.
	go func() {
		defer wg.Done()
		defer entry.close()
		for {
			msgType, data, err := wsConn.Read(entry.ctx)
			if err != nil {
				return
			}
			if msgType != websocket.MessageBinary {
				_ = wsConn.Close(websocket.StatusUnsupportedData, "binary frames required")
				return
			}
			if _, err := decodeHerdrFrameBytes(data); err != nil {
				_ = wsConn.Close(websocket.StatusPolicyViolation, "invalid herdr frame")
				return
			}
			if err := entry.writeStdinFull(data); err != nil {
				return
			}
		}
	}()

	wg.Wait()
}
