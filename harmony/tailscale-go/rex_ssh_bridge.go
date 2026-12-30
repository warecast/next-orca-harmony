package main

import (
	"bufio"
	"context"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/coder/websocket"
	"golang.org/x/crypto/ssh"
)

const (
	sshModeRex          = "rex"
	rexAllowedCtrlPath  = "/api/control"
	rexAllowedDataPath  = "/api/data"
	rexDefaultReadLimit = 4 * 1024 * 1024
)

type rexModeHandler struct{}

func (rexModeHandler) name() string                 { return sshModeRex }
func (rexModeHandler) defaultRemoteCommand() string { return "" }
func (rexModeHandler) wsReadLimit() int64           { return rexDefaultReadLimit }
func (rexModeHandler) handshake(_ io.WriteCloser, _ *bufio.Reader, _ time.Duration) (json.RawMessage, error) {
	return nil, errors.New("rex mode uses direct unix socket proxy")
}
func (rexModeHandler) classifyHandshakeFailure(err error, _ error, stderr string) (string, string) {
	if stderr != "" {
		return sshErrorHandshakeFailed, stderr
	}
	return sshErrorHandshakeFailed, err.Error()
}
func (rexModeHandler) serveWS(_ *websocket.Conn, _ *sshBridgeEntry) {}

func sanitizeRexSocketPath(raw string) (string, error) {
	p := strings.TrimSpace(raw)
	if p == "" {
		return "", nil
	}
	if !strings.HasPrefix(p, "/") || strings.ContainsAny(p, "\r\n\x00") {
		return "", errors.New("rex socket path must be an absolute path")
	}
	return p, nil
}

func resolveRemoteRexSocketPath(client *ssh.Client, override string, timeout time.Duration) (string, error) {
	clean, err := sanitizeRexSocketPath(override)
	if err != nil {
		return "", err
	}
	if clean != "" {
		return clean, nil
	}
	session, err := client.NewSession()
	if err != nil {
		return "", fmt.Errorf("open rex socket probe session: %w", err)
	}
	defer func() {
		_ = session.Close()
	}()
	outCh := make(chan []byte, 1)
	errCh := make(chan error, 1)
	go func() {
		out, runErr := session.Output(`sh -c 'if [ -n "${XDG_RUNTIME_DIR:-}" ] && [ -S "$XDG_RUNTIME_DIR/rex/server.sock" ]; then printf "%s" "$XDG_RUNTIME_DIR/rex/server.sock"; else printf "/run/user/%s/rex/server.sock" "$(id -u)"; fi'`)
		if runErr != nil {
			errCh <- runErr
			return
		}
		outCh <- out
	}()
	timer := time.NewTimer(timeout)
	defer timer.Stop()
	select {
	case out := <-outCh:
		resolved, pErr := sanitizeRexSocketPath(string(out))
		if pErr != nil || resolved == "" {
			return "", errors.New("could not determine remote rex socket path")
		}
		return resolved, nil
	case runErr := <-errCh:
		return "", fmt.Errorf("probe remote rex socket: %w", runErr)
	case <-timer.C:
		_ = session.Close()
		return "", errors.New("probe remote rex socket timed out")
	}
}

func authorizeRexRequest(r *http.Request, expectedToken []byte) bool {
	var provided string
	auth := r.Header.Get("Authorization")
	const prefix = "Bearer "
	if len(auth) > len(prefix) && auth[:len(prefix)] == prefix {
		provided = auth[len(prefix):]
	} else {
		provided = r.URL.Query().Get("token")
	}
	if len(provided) == 0 || len(provided) != len(expectedToken) {
		return false
	}
	return subtle.ConstantTimeCompare([]byte(provided), expectedToken) == 1
}

type unixDialerFunc func(socketPath string) (net.Conn, error)

func newRexProxyHandler(socketPath string, token []byte, dialUnix unixDialerFunc, onActivity func() bool) http.Handler {
	mux := http.NewServeMux()
	handle := func(w http.ResponseWriter, r *http.Request) {
		if !authorizeRexRequest(r, token) {
			http.Error(w, "unauthorized", http.StatusUnauthorized)
			return
		}
		if onActivity != nil && !onActivity() {
			http.Error(w, "bridge closed", http.StatusServiceUnavailable)
			return
		}
		if r.Method != http.MethodGet || (r.URL.Path != rexAllowedCtrlPath && r.URL.Path != rexAllowedDataPath) {
			http.Error(w, "not found", http.StatusNotFound)
			return
		}
		remoteConn, err := dialUnix(socketPath)
		if err != nil {
			http.Error(w, "rex socket dial failed: "+err.Error(), http.StatusBadGateway)
			return
		}
		hj, ok := w.(http.Hijacker)
		if !ok {
			_ = remoteConn.Close()
			http.Error(w, "hijack unsupported", http.StatusInternalServerError)
			return
		}
		clientConn, clientBuf, err := hj.Hijack()
		if err != nil {
			_ = remoteConn.Close()
			return
		}
		defer func() {
			_ = clientConn.Close()
			_ = remoteConn.Close()
		}()

		// Strip loopback-only auth credentials and rewrite Host before forwarding over the Unix socket.
		outReq := r.Clone(r.Context())
		q := outReq.URL.Query()
		q.Del("token")
		outReq.URL.RawQuery = q.Encode()
		outReq.URL.Scheme = ""
		outReq.URL.Host = ""
		outReq.Host = "localhost"
		outReq.RequestURI = ""
		outReq.Header.Del("Authorization")
		if err := outReq.Write(remoteConn); err != nil {
			return
		}

		var wg sync.WaitGroup
		wg.Add(2)
		go func() {
			defer wg.Done()
			if clientBuf.Reader.Buffered() > 0 {
				buffered := make([]byte, clientBuf.Reader.Buffered())
				if _, rErr := io.ReadFull(clientBuf, buffered); rErr == nil {
					_, _ = remoteConn.Write(buffered)
				}
			}
			_, _ = io.Copy(remoteConn, clientConn)
			if cw, ok := remoteConn.(interface{ CloseWrite() error }); ok {
				_ = cw.CloseWrite()
			}
		}()
		go func() {
			defer wg.Done()
			_, _ = io.Copy(clientConn, remoteConn)
			if cw, ok := clientConn.(interface{ CloseWrite() error }); ok {
				_ = cw.CloseWrite()
			}
		}()
		wg.Wait()
	}
	mux.HandleFunc(rexAllowedCtrlPath, handle)
	mux.HandleFunc(rexAllowedDataPath, handle)
	return mux
}

func (rexModeHandler) openDirect(
	m *sshBridgeManager,
	modeName string,
	cfg sshOpenConfig,
	sshClient *ssh.Client,
	hostKey *capturedHostKey,
	keyInstalled bool,
	keyInstallErr string,
	dialTimeout time.Duration,
	keepaliveInterval time.Duration,
) sshBridgeResponse {
	if _, err := sanitizeRexSocketPath(cfg.RemoteCommand); err != nil {
		_ = sshClient.Close()
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorInvalidConfig,
			Mode:      modeName,
			Error:     err.Error(),
		}
	}
	socketPath, err := resolveRemoteRexSocketPath(sshClient, cfg.RemoteCommand, dialTimeout)
	if err != nil {
		_ = sshClient.Close()
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorHandshakeFailed,
			Mode:      modeName,
			Error:     err.Error(),
		}
	}

	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		_ = sshClient.Close()
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorDialFailed,
			Mode:      modeName,
			Error:     "listen loopback rex proxy: " + err.Error(),
		}
	}

	tokenRaw := make([]byte, 32)
	if _, err := rand.Read(tokenRaw); err != nil {
		_ = listener.Close()
		_ = sshClient.Close()
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorDialFailed,
			Mode:      modeName,
			Error:     "generate rex proxy token: " + err.Error(),
		}
	}
	tokenStr := hex.EncodeToString(tokenRaw)
	tcpAddr := listener.Addr().(*net.TCPAddr)
	localAddr := listener.Addr().String()
	bridgeID := fmt.Sprintf("%s-%d", modeName, m.seq.Add(1))
	ctx, cancel := context.WithCancel(context.Background())

	entry := &sshBridgeEntry{
		id:        bridgeID,
		mode:      rexModeHandler{},
		sshClient: sshClient,
		listener:  listener,
		localPort: tcpAddr.Port,
		localAddr: localAddr,
		wsToken:   []byte(tokenStr),
		ctx:       ctx,
		cancel:    cancel,
		onClose:   m.remove,
	}

	handler := newRexProxyHandler(
		socketPath,
		entry.wsToken,
		func(path string) (net.Conn, error) {
			return sshClient.Dial("unix", path)
		},
		func() bool {
			return entry.ctx.Err() == nil
		},
	)
	entry.httpServer = &http.Server{
		Handler:           handler,
		ReadHeaderTimeout: 5 * time.Second,
	}

	m.mu.Lock()
	m.bridges[bridgeID] = entry
	m.mu.Unlock()

	go func() {
		if srvErr := entry.httpServer.Serve(listener); srvErr != nil && !errors.Is(srvErr, http.ErrServerClosed) {
			entry.close()
		}
	}()
	if keepaliveInterval > 0 {
		go entry.keepaliveLoop(keepaliveInterval)
	}

	fp, kt := hostKey.get()
	helloBytes, _ := json.Marshal(map[string]string{
		"socketPath": socketPath,
	})
	return sshBridgeResponse{
		OK:                     true,
		Mode:                   modeName,
		BridgeID:               bridgeID,
		LocalPort:              tcpAddr.Port,
		LocalAddr:              localAddr,
		WSUrl:                  fmt.Sprintf("ws://%s%s", localAddr, rexAllowedCtrlPath),
		WSToken:                tokenStr,
		HostKeyFingerprint:     fp,
		HostKeyType:            kt,
		AuthorizedKeyInstalled: keyInstalled,
		AuthorizedKeyError:     keyInstallErr,
		Hello:                  helloBytes,
	}
}
