package main

import (
	"bufio"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/coder/websocket"
	"golang.org/x/crypto/ssh"
)

const (
	defaultSSHPort               = 22
	defaultHerdrDialTimeoutMs    = 10000
	defaultHerdrKeepaliveMs      = 15000
	defaultHerdrMaxBridges       = 16
	defaultHerdrStderrCapBytes   = 8192
	defaultHerdrRemoteCommand    = `PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH" exec hc connect`
	herdrErrorInvalidConfig      = "invalid_config"
	herdrErrorTailscaleNotRun    = "tailscale_not_running"
	herdrErrorDialFailed         = "dial_failed"
	herdrErrorHostKeyUnknown     = "host_key_unknown"
	herdrErrorHostKeyMismatch    = "host_key_mismatch"
	herdrErrorAuthFailed         = "auth_failed"
	herdrErrorHcMissing          = "hc_missing"
	herdrErrorHandshakeFailed    = "handshake_failed"
)

var (
	errHostKeyUnknown  = errors.New("ssh host key not yet trusted")
	errHostKeyMismatch = errors.New("ssh host key fingerprint mismatch")
)

type herdrKeypairResponse struct {
	OK                bool   `json:"ok"`
	Error             string `json:"error,omitempty"`
	PrivateKeyOpenSSH string `json:"privateKeyOpenSSH,omitempty"`
	AuthorizedKey     string `json:"authorizedKey,omitempty"`
	Fingerprint       string `json:"fingerprint,omitempty"`
}

type herdrOpenConfig struct {
	Host                       string `json:"host"`
	Port                       int    `json:"port,omitempty"`
	Username                   string `json:"username"`
	PrivateKey                 string `json:"privateKey"`
	Passphrase                 string `json:"passphrase,omitempty"`
	DialVia                    string `json:"dialVia,omitempty"`
	ExpectedHostKeyFingerprint string `json:"expectedHostKeyFingerprint,omitempty"`
	AcceptUnknownHostKey       bool   `json:"acceptUnknownHostKey,omitempty"`
	RemoteCommand              string `json:"remoteCommand,omitempty"`
	DialTimeoutMs              int    `json:"dialTimeoutMs,omitempty"`
	KeepaliveIntervalMs        *int   `json:"keepaliveIntervalMs,omitempty"`
}

type herdrBridgeResponse struct {
	OK                 bool            `json:"ok"`
	Error              string          `json:"error,omitempty"`
	ErrorCode          string          `json:"errorCode,omitempty"`
	BridgeID           string          `json:"bridgeId,omitempty"`
	LocalPort          int             `json:"localPort,omitempty"`
	LocalAddr          string          `json:"localAddr,omitempty"`
	WSUrl              string          `json:"wsUrl,omitempty"`
	WSToken            string          `json:"wsToken,omitempty"`
	HostKeyFingerprint string          `json:"hostKeyFingerprint,omitempty"`
	HostKeyType        string          `json:"hostKeyType,omitempty"`
	Hello              json.RawMessage `json:"hello,omitempty"`
}

func generateHerdrKeypair() herdrKeypairResponse {
	pub, priv, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		return herdrKeypairResponse{OK: false, Error: "generate ed25519 key: " + err.Error()}
	}
	block, err := ssh.MarshalPrivateKey(priv, "podpilot-harmony")
	if err != nil {
		return herdrKeypairResponse{OK: false, Error: "marshal openssh private key: " + err.Error()}
	}
	sshPub, err := ssh.NewPublicKey(pub)
	if err != nil {
		return herdrKeypairResponse{OK: false, Error: "convert ssh public key: " + err.Error()}
	}
	return herdrKeypairResponse{
		OK:                true,
		PrivateKeyOpenSSH: string(pem.EncodeToMemory(block)),
		AuthorizedKey:     strings.TrimSpace(string(ssh.MarshalAuthorizedKey(sshPub))),
		Fingerprint:       ssh.FingerprintSHA256(sshPub),
	}
}

type boundedBuffer struct {
	mu  sync.Mutex
	max int
	buf []byte
}

func (b *boundedBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.max <= 0 {
		return len(p), nil
	}
	if len(p) >= b.max {
		b.buf = append(b.buf[:0], p[len(p)-b.max:]...)
		return len(p), nil
	}
	if len(b.buf)+len(p) > b.max {
		drop := len(b.buf) + len(p) - b.max
		b.buf = append(b.buf[:0], b.buf[drop:]...)
	}
	b.buf = append(b.buf, p...)
	return len(p), nil
}

func (b *boundedBuffer) String() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return string(b.buf)
}

type capturedHostKey struct {
	mu          sync.Mutex
	fingerprint string
	keyType     string
}

func (c *capturedHostKey) record(key ssh.PublicKey) (string, string) {
	fp := ssh.FingerprintSHA256(key)
	kt := key.Type()
	c.mu.Lock()
	c.fingerprint = fp
	c.keyType = kt
	c.mu.Unlock()
	return fp, kt
}

func (c *capturedHostKey) get() (string, string) {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.fingerprint, c.keyType
}

type herdrBridgeEntry struct {
	id         string
	sshClient  *ssh.Client
	session    *ssh.Session
	stdin      io.WriteCloser
	stdinMu    sync.Mutex
	bufStdout  *bufio.Reader
	listener   net.Listener
	httpServer *http.Server
	localPort  int
	localAddr  string
	wsToken    []byte
	wsAttached atomic.Bool

	ctx       context.Context
	cancel    context.CancelFunc
	closeOnce sync.Once
	onClose   func(id string)

	wsConnMu sync.Mutex
	wsConn   *websocket.Conn
}

func (e *herdrBridgeEntry) setWSConn(c *websocket.Conn) {
	e.wsConnMu.Lock()
	e.wsConn = c
	e.wsConnMu.Unlock()
}

func (e *herdrBridgeEntry) close() {
	e.closeOnce.Do(func() {
		e.cancel()
		if e.onClose != nil {
			e.onClose(e.id)
		}
		e.wsConnMu.Lock()
		c := e.wsConn
		e.wsConn = nil
		e.wsConnMu.Unlock()
		if c != nil {
			_ = c.Close(websocket.StatusGoingAway, "bridge closed")
		}
		if e.httpServer != nil {
			_ = e.httpServer.Close()
		}
		if e.listener != nil {
			_ = e.listener.Close()
		}
		if e.stdin != nil {
			_ = e.stdin.Close()
		}
		if e.session != nil {
			_ = e.session.Close()
		}
		if e.sshClient != nil {
			_ = e.sshClient.Close()
		}
	})
}

func (e *herdrBridgeEntry) writeStdinFull(data []byte) error {
	e.stdinMu.Lock()
	defer e.stdinMu.Unlock()
	written := 0
	for written < len(data) {
		n, err := e.stdin.Write(data[written:])
		if err != nil {
			return err
		}
		written += n
	}
	return nil
}

func (e *herdrBridgeEntry) authorize(r *http.Request) bool {
	auth := r.Header.Get("Authorization")
	const prefix = "Bearer "
	if len(auth) <= len(prefix) || auth[:len(prefix)] != prefix {
		return false
	}
	provided := []byte(auth[len(prefix):])
	if len(provided) != len(e.wsToken) {
		return false
	}
	return subtle.ConstantTimeCompare(provided, e.wsToken) == 1
}

func (e *herdrBridgeEntry) serveWS(w http.ResponseWriter, r *http.Request) {
	if !e.authorize(r) {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	if !e.wsAttached.CompareAndSwap(false, true) {
		http.Error(w, "bridge already attached", http.StatusConflict)
		return
	}
	wsConn, err := websocket.Accept(w, r, &websocket.AcceptOptions{
		InsecureSkipVerify: true, // Loopback-only listener gated by constant-time Bearer token.
	})
	if err != nil {
		e.wsAttached.Store(false)
		return
	}
	wsConn.SetReadLimit(int64(herdrFrameHeaderBytes + herdrMaxPayloadBytes))
	e.setWSConn(wsConn)
	defer e.close()

	var wg sync.WaitGroup
	wg.Add(2)

	// Pump 1: SSH stdout (buffered herdr frames) -> WebSocket binary messages.
	go func() {
		defer wg.Done()
		defer e.close()
		for {
			frame, err := readHerdrFrame(e.bufStdout)
			if err != nil {
				return
			}
			if err := wsConn.Write(e.ctx, websocket.MessageBinary, frame); err != nil {
				return
			}
		}
	}()

	// Pump 2: WebSocket binary messages -> validated herdr frames -> SSH stdin.
	go func() {
		defer wg.Done()
		defer e.close()
		for {
			msgType, data, err := wsConn.Read(e.ctx)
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
			if err := e.writeStdinFull(data); err != nil {
				return
			}
		}
	}()

	wg.Wait()
}

func (e *herdrBridgeEntry) keepaliveLoop(interval time.Duration) {
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		select {
		case <-e.ctx.Done():
			return
		case <-ticker.C:
			if _, _, err := e.sshClient.SendRequest("keepalive@openssh.com", true, nil); err != nil {
				e.close()
				return
			}
		}
	}
}

type herdrBridgeManager struct {
	mu         sync.Mutex
	bridges    map[string]*herdrBridgeEntry
	maxBridges int
	seq        atomic.Uint64
}

func newHerdrBridgeManager() *herdrBridgeManager {
	return &herdrBridgeManager{
		bridges:    make(map[string]*herdrBridgeEntry),
		maxBridges: defaultHerdrMaxBridges,
	}
}

func (m *herdrBridgeManager) remove(id string) {
	m.mu.Lock()
	delete(m.bridges, id)
	m.mu.Unlock()
}

func (m *herdrBridgeManager) closeBridge(id string) {
	m.mu.Lock()
	entry := m.bridges[id]
	delete(m.bridges, id)
	m.mu.Unlock()
	if entry != nil {
		entry.close()
	}
}

func (m *herdrBridgeManager) closeAll() {
	m.mu.Lock()
	list := make([]*herdrBridgeEntry, 0, len(m.bridges))
	for id, entry := range m.bridges {
		list = append(list, entry)
		delete(m.bridges, id)
	}
	m.mu.Unlock()
	for _, entry := range list {
		entry.close()
	}
}

func parseHerdrSigner(privateKey, passphrase string) (ssh.Signer, error) {
	keyBytes := []byte(privateKey)
	if passphrase != "" {
		return ssh.ParsePrivateKeyWithPassphrase(keyBytes, []byte(passphrase))
	}
	return ssh.ParsePrivateKey(keyBytes)
}

func isSSHAuthError(err error) bool {
	if err == nil {
		return false
	}
	lower := strings.ToLower(err.Error())
	return strings.Contains(lower, "unable to authenticate") ||
		strings.Contains(lower, "no supported methods remain")
}

func isHcMissingFailure(waitErr error, stderr string) bool {
	var exitErr *ssh.ExitError
	if errors.As(waitErr, &exitErr) && exitErr.ExitStatus() == 127 {
		return true
	}
	lower := strings.ToLower(stderr)
	return strings.Contains(lower, "not found") || strings.Contains(lower, "no such file")
}

func (m *herdrBridgeManager) open(cfg herdrOpenConfig, dial dialFunc) herdrBridgeResponse {
	host := strings.TrimSpace(cfg.Host)
	username := strings.TrimSpace(cfg.Username)
	if host == "" || username == "" || strings.TrimSpace(cfg.PrivateKey) == "" {
		return herdrBridgeResponse{
			OK:        false,
			ErrorCode: herdrErrorInvalidConfig,
			Error:     "host, username, and privateKey are required",
		}
	}
	port := cfg.Port
	if port <= 0 || port > 65535 {
		port = defaultSSHPort
	}
	dialTimeout := time.Duration(cfg.DialTimeoutMs) * time.Millisecond
	if dialTimeout <= 0 {
		dialTimeout = defaultHerdrDialTimeoutMs * time.Millisecond
	}
	keepaliveInterval := defaultHerdrKeepaliveMs * time.Millisecond
	if cfg.KeepaliveIntervalMs != nil {
		if *cfg.KeepaliveIntervalMs <= 0 {
			keepaliveInterval = 0
		} else {
			keepaliveInterval = time.Duration(*cfg.KeepaliveIntervalMs) * time.Millisecond
		}
	}
	remoteCmd := strings.TrimSpace(cfg.RemoteCommand)
	if remoteCmd == "" {
		remoteCmd = defaultHerdrRemoteCommand
	}

	m.mu.Lock()
	full := m.maxBridges > 0 && len(m.bridges) >= m.maxBridges
	m.mu.Unlock()
	if full {
		return herdrBridgeResponse{
			OK:        false,
			ErrorCode: herdrErrorDialFailed,
			Error:     "too many open herdr bridges",
		}
	}

	signer, err := parseHerdrSigner(cfg.PrivateKey, cfg.Passphrase)
	if err != nil {
		return herdrBridgeResponse{
			OK:        false,
			ErrorCode: herdrErrorInvalidConfig,
			Error:     "invalid private key: " + err.Error(),
		}
	}

	expectedFP := strings.TrimSpace(cfg.ExpectedHostKeyFingerprint)
	var hostKey capturedHostKey
	sshConfig := &ssh.ClientConfig{
		User:    username,
		Auth:    []ssh.AuthMethod{ssh.PublicKeys(signer)},
		Timeout: dialTimeout,
		HostKeyCallback: func(_ string, _ net.Addr, key ssh.PublicKey) error {
			fp, _ := hostKey.record(key)
			if expectedFP != "" {
				if fp != expectedFP {
					return errHostKeyMismatch
				}
				return nil
			}
			if !cfg.AcceptUnknownHostKey {
				return errHostKeyUnknown
			}
			return nil
		},
	}

	targetAddr := net.JoinHostPort(host, strconv.Itoa(port))
	dialCtx, dialCancel := context.WithTimeout(context.Background(), dialTimeout)
	rawConn, err := dial(dialCtx, "tcp", targetAddr)
	dialCancel()
	if err != nil {
		return herdrBridgeResponse{
			OK:        false,
			ErrorCode: herdrErrorDialFailed,
			Error:     "dial failed: " + err.Error(),
		}
	}

	_ = rawConn.SetDeadline(time.Now().Add(dialTimeout))
	sshConn, chans, reqs, err := ssh.NewClientConn(rawConn, targetAddr, sshConfig)
	_ = rawConn.SetDeadline(time.Time{})
	if err != nil {
		_ = rawConn.Close()
		fp, kt := hostKey.get()
		if errors.Is(err, errHostKeyUnknown) {
			return herdrBridgeResponse{
				OK:                 false,
				ErrorCode:          herdrErrorHostKeyUnknown,
				Error:              errHostKeyUnknown.Error(),
				HostKeyFingerprint: fp,
				HostKeyType:        kt,
			}
		}
		if errors.Is(err, errHostKeyMismatch) {
			return herdrBridgeResponse{
				OK:                 false,
				ErrorCode:          herdrErrorHostKeyMismatch,
				Error:              errHostKeyMismatch.Error(),
				HostKeyFingerprint: fp,
				HostKeyType:        kt,
			}
		}
		if isSSHAuthError(err) {
			return herdrBridgeResponse{
				OK:                 false,
				ErrorCode:          herdrErrorAuthFailed,
				Error:              err.Error(),
				HostKeyFingerprint: fp,
				HostKeyType:        kt,
			}
		}
		return herdrBridgeResponse{
			OK:                 false,
			ErrorCode:          herdrErrorDialFailed,
			Error:              "ssh handshake failed: " + err.Error(),
			HostKeyFingerprint: fp,
			HostKeyType:        kt,
		}
	}

	sshClient := ssh.NewClient(sshConn, chans, reqs)
	cleanupSSH := func() {
		_ = sshClient.Close()
	}

	session, err := sshClient.NewSession()
	if err != nil {
		cleanupSSH()
		return herdrBridgeResponse{
			OK:        false,
			ErrorCode: herdrErrorHandshakeFailed,
			Error:     "open ssh session: " + err.Error(),
		}
	}

	stdin, err := session.StdinPipe()
	if err != nil {
		_ = session.Close()
		cleanupSSH()
		return herdrBridgeResponse{
			OK:        false,
			ErrorCode: herdrErrorHandshakeFailed,
			Error:     "ssh stdin pipe: " + err.Error(),
		}
	}
	stdout, err := session.StdoutPipe()
	if err != nil {
		_ = stdin.Close()
		_ = session.Close()
		cleanupSSH()
		return herdrBridgeResponse{
			OK:        false,
			ErrorCode: herdrErrorHandshakeFailed,
			Error:     "ssh stdout pipe: " + err.Error(),
		}
	}
	stderrBuf := &boundedBuffer{max: defaultHerdrStderrCapBytes}
	session.Stderr = stderrBuf

	if err := session.Start(remoteCmd); err != nil {
		_ = stdin.Close()
		_ = session.Close()
		cleanupSSH()
		return herdrBridgeResponse{
			OK:        false,
			ErrorCode: herdrErrorHandshakeFailed,
			Error:     "start remote command: " + err.Error(),
		}
	}

	bufStdout := bufio.NewReader(stdout)
	helloRaw, err := performHerdrHello(stdin, bufStdout, dialTimeout)
	if err != nil {
		waitCh := make(chan error, 1)
		go func() {
			waitCh <- session.Wait()
		}()
		var waitErr error
		waitTimer := time.NewTimer(500 * time.Millisecond)
		select {
		case waitErr = <-waitCh:
			waitTimer.Stop()
		case <-waitTimer.C:
		}
		_ = stdin.Close()
		_ = session.Close()
		cleanupSSH()
		stderrText := strings.TrimSpace(stderrBuf.String())
		if isHcMissingFailure(waitErr, stderrText) {
			msg := "hc not found on remote host"
			if stderrText != "" {
				msg = stderrText
			}
			return herdrBridgeResponse{
				OK:        false,
				ErrorCode: herdrErrorHcMissing,
				Error:     msg,
			}
		}
		msg := err.Error()
		if stderrText != "" {
			msg = msg + ": " + stderrText
		}
		return herdrBridgeResponse{
			OK:        false,
			ErrorCode: herdrErrorHandshakeFailed,
			Error:     msg,
		}
	}

	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		_ = stdin.Close()
		_ = session.Close()
		cleanupSSH()
		return herdrBridgeResponse{
			OK:        false,
			ErrorCode: herdrErrorDialFailed,
			Error:     "listen loopback ws: " + err.Error(),
		}
	}

	tokenRaw := make([]byte, 32)
	if _, err := rand.Read(tokenRaw); err != nil {
		_ = listener.Close()
		_ = stdin.Close()
		_ = session.Close()
		cleanupSSH()
		return herdrBridgeResponse{
			OK:        false,
			ErrorCode: herdrErrorDialFailed,
			Error:     "generate ws token: " + err.Error(),
		}
	}
	wsTokenStr := hex.EncodeToString(tokenRaw)
	tcpAddr := listener.Addr().(*net.TCPAddr)
	localAddr := listener.Addr().String()
	bridgeID := fmt.Sprintf("herdr-%d", m.seq.Add(1))
	ctx, cancel := context.WithCancel(context.Background())

	entry := &herdrBridgeEntry{
		id:        bridgeID,
		sshClient: sshClient,
		session:   session,
		stdin:     stdin,
		bufStdout: bufStdout,
		listener:  listener,
		localPort: tcpAddr.Port,
		localAddr: localAddr,
		wsToken:   []byte(wsTokenStr),
		ctx:       ctx,
		cancel:    cancel,
		onClose:   m.remove,
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/ws", entry.serveWS)
	entry.httpServer = &http.Server{
		Handler:           mux,
		ReadHeaderTimeout: 5 * time.Second,
	}

	m.mu.Lock()
	m.bridges[bridgeID] = entry
	m.mu.Unlock()

	go func() {
		if err := entry.httpServer.Serve(listener); err != nil && !errors.Is(err, http.ErrServerClosed) {
			entry.close()
		}
	}()
	if keepaliveInterval > 0 {
		go entry.keepaliveLoop(keepaliveInterval)
	}

	fp, kt := hostKey.get()
	return herdrBridgeResponse{
		OK:                 true,
		BridgeID:           bridgeID,
		LocalPort:          tcpAddr.Port,
		LocalAddr:          localAddr,
		WSUrl:              fmt.Sprintf("ws://%s/ws", localAddr),
		WSToken:            wsTokenStr,
		HostKeyFingerprint: fp,
		HostKeyType:        kt,
		Hello:              helloRaw,
	}
}
