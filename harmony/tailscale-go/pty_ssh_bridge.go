package main

import (
	"bufio"
	"encoding/json"
	"io"
	"strings"
	"sync"
	"time"

	"github.com/coder/websocket"
	"golang.org/x/crypto/ssh"
)

const (
	sshModePty         = "pty"
	sshModePtyAlias    = "ssh"
	ptyDefaultCols     = 80
	ptyDefaultRows     = 24
	ptyMinCols         = 20
	ptyMaxCols         = 400
	ptyMinRows         = 8
	ptyMaxRows         = 200
	ptyChunkBytes      = 32 * 1024
	ptyWSReadLimit     = 1 * 1024 * 1024
	ptyTerminalTermEnv = "xterm-256color"
)

type ptyControlMessage struct {
	Type string `json:"type"`
	Cols int    `json:"cols,omitempty"`
	Rows int    `json:"rows,omitempty"`
	Data string `json:"data,omitempty"`
}

func clampPtyDims(cols, rows int) (int, int) {
	if cols <= 0 {
		cols = ptyDefaultCols
	} else if cols < ptyMinCols {
		cols = ptyMinCols
	} else if cols > ptyMaxCols {
		cols = ptyMaxCols
	}
	if rows <= 0 {
		rows = ptyDefaultRows
	} else if rows < ptyMinRows {
		rows = ptyMinRows
	} else if rows > ptyMaxRows {
		rows = ptyMaxRows
	}
	return cols, rows
}

type ptyModeHandler struct{}

func (ptyModeHandler) name() string {
	return sshModePty
}

func (ptyModeHandler) defaultRemoteCommand() string {
	return ""
}

func (ptyModeHandler) startSession(session *ssh.Session, remoteCmd string, cfg sshOpenConfig) error {
	cols, rows := clampPtyDims(cfg.Cols, cfg.Rows)
	modes := ssh.TerminalModes{
		ssh.ECHO:          1,
		ssh.TTY_OP_ISPEED: 14400,
		ssh.TTY_OP_OSPEED: 14400,
	}
	if err := session.RequestPty(ptyTerminalTermEnv, rows, cols, modes); err != nil {
		return err
	}
	if strings.TrimSpace(remoteCmd) != "" {
		return session.Start(remoteCmd)
	}
	return session.Shell()
}

func (ptyModeHandler) handshake(_ io.WriteCloser, _ *bufio.Reader, _ time.Duration) (json.RawMessage, error) {
	return json.RawMessage(`{"protocol":"ssh-pty"}`), nil
}

func (ptyModeHandler) classifyHandshakeFailure(err error, _ error, stderrText string) (string, string) {
	msg := err.Error()
	if stderrText != "" {
		msg = msg + ": " + stderrText
	}
	return sshErrorHandshakeFailed, msg
}

func (ptyModeHandler) wsReadLimit() int64 {
	return ptyWSReadLimit
}

func (ptyModeHandler) serveWS(wsConn *websocket.Conn, entry *sshBridgeEntry) {
	var wg sync.WaitGroup
	wg.Add(2)

	// Pump 1: SSH PTY stdout -> WebSocket binary chunks, then {"type":"exit"} on EOF.
	go func() {
		defer wg.Done()
		defer entry.close()
		buf := make([]byte, ptyChunkBytes)
		for {
			n, err := entry.bufStdout.Read(buf)
			if n > 0 {
				if writeErr := wsConn.Write(entry.ctx, websocket.MessageBinary, buf[:n]); writeErr != nil {
					return
				}
			}
			if err != nil {
				if err == io.EOF {
					exitMsg, _ := json.Marshal(ptyControlMessage{Type: "exit"})
					_ = wsConn.Write(entry.ctx, websocket.MessageText, exitMsg)
				}
				return
			}
		}
	}()

	// Pump 2: WebSocket binary bytes / JSON control frames -> SSH PTY stdin / WindowChange.
	go func() {
		defer wg.Done()
		defer entry.close()
		for {
			msgType, data, err := wsConn.Read(entry.ctx)
			if err != nil {
				return
			}
			if msgType == websocket.MessageBinary {
				if len(data) == 0 {
					continue
				}
				if err := entry.writeStdinFull(data); err != nil {
					return
				}
				continue
			}
			if msgType != websocket.MessageText {
				continue
			}
			var ctrl ptyControlMessage
			if err := json.Unmarshal(data, &ctrl); err != nil {
				continue
			}
			switch ctrl.Type {
			case "resize":
				cols, rows := clampPtyDims(ctrl.Cols, ctrl.Rows)
				if entry.session != nil {
					_ = entry.session.WindowChange(rows, cols)
				}
			case "input":
				if len(ctrl.Data) > 0 {
					if err := entry.writeStdinFull([]byte(ctrl.Data)); err != nil {
						return
					}
				}
			}
		}
	}()

	wg.Wait()
}
