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
	defaultSSHPort           = 22
	defaultSSHDialTimeoutMs  = 10000
	defaultSSHKeepaliveMs    = 15000
	defaultSSHMaxBridges     = 16
	defaultSSHStderrCapBytes = 8192

	sshModeHerdr = "herdr"

	sshErrorInvalidConfig   = "invalid_config"
	sshErrorTailscaleNotRun = "tailscale_not_running"
	sshErrorDialFailed      = "dial_failed"
	sshErrorHostKeyUnknown  = "host_key_unknown"
	sshErrorHostKeyMismatch = "host_key_mismatch"
	sshErrorAuthFailed      = "auth_failed"
	sshErrorHandshakeFailed = "handshake_failed"
)

var (
	errHostKeyUnknown  = errors.New("ssh host key not yet trusted")
	errHostKeyMismatch = errors.New("ssh host key fingerprint mismatch")
)

type sshKeypairResponse struct {
	OK                bool   `json:"ok"`
	Error             string `json:"error,omitempty"`
	PrivateKeyOpenSSH string `json:"privateKeyOpenSSH,omitempty"`
	AuthorizedKey     string `json:"authorizedKey,omitempty"`
	Fingerprint       string `json:"fingerprint,omitempty"`
}

type sshOpenConfig struct {
	Mode                       string `json:"mode,omitempty"`
	Host                       string `json:"host"`
	Port                       int    `json:"port,omitempty"`
	Username                   string `json:"username"`
	PrivateKey                 string `json:"privateKey,omitempty"`
	Passphrase                 string `json:"passphrase,omitempty"`
	Password                   string `json:"password,omitempty"`
	InstallAuthorizedKey       string `json:"installAuthorizedKey,omitempty"`
	DialVia                    string `json:"dialVia,omitempty"`
	ExpectedHostKeyFingerprint string `json:"expectedHostKeyFingerprint,omitempty"`
	AcceptUnknownHostKey       bool   `json:"acceptUnknownHostKey,omitempty"`
	RemoteCommand              string `json:"remoteCommand,omitempty"`
	DialTimeoutMs              int    `json:"dialTimeoutMs,omitempty"`
	KeepaliveIntervalMs        *int   `json:"keepaliveIntervalMs,omitempty"`
	Cols                       int    `json:"cols,omitempty"`
	Rows                       int    `json:"rows,omitempty"`
}

type sshBridgeResponse struct {
	OK                     bool            `json:"ok"`
	Error                  string          `json:"error,omitempty"`
	ErrorCode              string          `json:"errorCode,omitempty"`
	Mode                   string          `json:"mode,omitempty"`
	BridgeID               string          `json:"bridgeId,omitempty"`
	LocalPort              int             `json:"localPort,omitempty"`
	LocalAddr              string          `json:"localAddr,omitempty"`
	WSUrl                  string          `json:"wsUrl,omitempty"`
	WSToken                string          `json:"wsToken,omitempty"`
	HostKeyFingerprint     string          `json:"hostKeyFingerprint,omitempty"`
	HostKeyType            string          `json:"hostKeyType,omitempty"`
	AuthorizedKeyInstalled bool            `json:"authorizedKeyInstalled,omitempty"`
	AuthorizedKeyError     string          `json:"authorizedKeyError,omitempty"`
	Hello                  json.RawMessage `json:"hello,omitempty"`
}

type sshModeHandler interface {
	name() string
	defaultRemoteCommand() string
	handshake(stdin io.WriteCloser, bufStdout *bufio.Reader, timeout time.Duration) (json.RawMessage, error)
	classifyHandshakeFailure(err error, waitErr error, stderr string) (errorCode string, message string)
	wsReadLimit() int64
	serveWS(wsConn *websocket.Conn, entry *sshBridgeEntry)
}

type sshSessionStarter interface {
	startSession(session *ssh.Session, remoteCmd string, cfg sshOpenConfig) error
}

type sshDirectBridge interface {
	openDirect(
		m *sshBridgeManager,
		modeName string,
		cfg sshOpenConfig,
		sshClient *ssh.Client,
		hostKey *capturedHostKey,
		keyInstalled bool,
		keyInstallErr string,
		dialTimeout time.Duration,
		keepaliveInterval time.Duration,
	) sshBridgeResponse
}

func generateSSHKeypair() sshKeypairResponse {
	pub, priv, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		return sshKeypairResponse{OK: false, Error: "generate ed25519 key: " + err.Error()}
	}
	block, err := ssh.MarshalPrivateKey(priv, "podpilot-harmony")
	if err != nil {
		return sshKeypairResponse{OK: false, Error: "marshal openssh private key: " + err.Error()}
	}
	sshPub, err := ssh.NewPublicKey(pub)
	if err != nil {
		return sshKeypairResponse{OK: false, Error: "convert ssh public key: " + err.Error()}
	}
	return sshKeypairResponse{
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

type sshBridgeEntry struct {
	id         string
	mode       sshModeHandler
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

func (e *sshBridgeEntry) setWSConn(c *websocket.Conn) {
	e.wsConnMu.Lock()
	e.wsConn = c
	e.wsConnMu.Unlock()
}

func (e *sshBridgeEntry) close() {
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

func (e *sshBridgeEntry) writeStdinFull(data []byte) error {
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

func (e *sshBridgeEntry) authorize(r *http.Request) bool {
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

func (e *sshBridgeEntry) serveWS(w http.ResponseWriter, r *http.Request) {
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
	if limit := e.mode.wsReadLimit(); limit > 0 {
		wsConn.SetReadLimit(limit)
	}
	e.setWSConn(wsConn)
	defer e.close()
	e.mode.serveWS(wsConn, e)
}

func (e *sshBridgeEntry) keepaliveLoop(interval time.Duration) {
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

type sshBridgeManager struct {
	mu         sync.Mutex
	bridges    map[string]*sshBridgeEntry
	modes      map[string]sshModeHandler
	maxBridges int
	seq        atomic.Uint64
}

func newSSHBridgeManager() *sshBridgeManager {
	m := &sshBridgeManager{
		bridges:    make(map[string]*sshBridgeEntry),
		modes:      make(map[string]sshModeHandler),
		maxBridges: defaultSSHMaxBridges,
	}
	m.registerMode(herdrModeHandler{})
	m.registerMode(tmuxModeHandler{})
	m.registerMode(ptyModeHandler{})
	m.registerMode(rexModeHandler{})
	return m
}

func (m *sshBridgeManager) registerMode(handler sshModeHandler) {
	m.mu.Lock()
	m.modes[handler.name()] = handler
	m.mu.Unlock()
}

func (m *sshBridgeManager) lookupMode(raw string) (sshModeHandler, string) {
	modeName := strings.ToLower(strings.TrimSpace(raw))
	if modeName == "" {
		modeName = sshModeHerdr
	} else if modeName == sshModeTmuxCC {
		modeName = sshModeTmux
	} else if modeName == sshModePtyAlias {
		modeName = sshModePty
	}
	m.mu.Lock()
	handler := m.modes[modeName]
	m.mu.Unlock()
	return handler, modeName
}

func (m *sshBridgeManager) remove(id string) {
	m.mu.Lock()
	delete(m.bridges, id)
	m.mu.Unlock()
}

func (m *sshBridgeManager) closeBridge(id string) {
	m.mu.Lock()
	entry := m.bridges[id]
	delete(m.bridges, id)
	m.mu.Unlock()
	if entry != nil {
		entry.close()
	}
}

func (m *sshBridgeManager) closeAll() {
	m.mu.Lock()
	list := make([]*sshBridgeEntry, 0, len(m.bridges))
	for id, entry := range m.bridges {
		list = append(list, entry)
		delete(m.bridges, id)
	}
	m.mu.Unlock()
	for _, entry := range list {
		entry.close()
	}
}

func (m *sshBridgeManager) gitRead(req sshGitReadRequest) sshGitReadResponse {
	return executeSSHGitRead(m, req)
}

func parseSSHSigner(privateKey, passphrase string) (ssh.Signer, error) {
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

func (m *sshBridgeManager) open(cfg sshOpenConfig, dial dialFunc) sshBridgeResponse {
	handler, modeName := m.lookupMode(cfg.Mode)
	if handler == nil {
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorInvalidConfig,
			Mode:      modeName,
			Error:     "unsupported ssh bridge mode: " + modeName,
		}
	}

	host := strings.TrimSpace(cfg.Host)
	username := strings.TrimSpace(cfg.Username)
	if host == "" || username == "" || (strings.TrimSpace(cfg.PrivateKey) == "" && cfg.Password == "") {
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorInvalidConfig,
			Mode:      modeName,
			Error:     "host, username, and either privateKey or password are required",
		}
	}
	port := cfg.Port
	if port <= 0 || port > 65535 {
		port = defaultSSHPort
	}
	dialTimeout := time.Duration(cfg.DialTimeoutMs) * time.Millisecond
	if dialTimeout <= 0 {
		dialTimeout = defaultSSHDialTimeoutMs * time.Millisecond
	}
	keepaliveInterval := defaultSSHKeepaliveMs * time.Millisecond
	if cfg.KeepaliveIntervalMs != nil {
		if *cfg.KeepaliveIntervalMs <= 0 {
			keepaliveInterval = 0
		} else {
			keepaliveInterval = time.Duration(*cfg.KeepaliveIntervalMs) * time.Millisecond
		}
	}
	remoteCmd := strings.TrimSpace(cfg.RemoteCommand)
	if remoteCmd == "" {
		remoteCmd = handler.defaultRemoteCommand()
	}

	m.mu.Lock()
	full := m.maxBridges > 0 && len(m.bridges) >= m.maxBridges
	m.mu.Unlock()
	if full {
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorDialFailed,
			Mode:      modeName,
			Error:     "too many open ssh bridges",
		}
	}

	authMethods, err := buildSSHAuthMethods(cfg)
	if err != nil {
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorInvalidConfig,
			Mode:      modeName,
			Error:     err.Error(),
		}
	}

	expectedFP := strings.TrimSpace(cfg.ExpectedHostKeyFingerprint)
	var hostKey capturedHostKey
	sshConfig := &ssh.ClientConfig{
		User:    username,
		Auth:    authMethods,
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
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorDialFailed,
			Mode:      modeName,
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
			return sshBridgeResponse{
				OK:                 false,
				ErrorCode:          sshErrorHostKeyUnknown,
				Mode:               modeName,
				Error:              errHostKeyUnknown.Error(),
				HostKeyFingerprint: fp,
				HostKeyType:        kt,
			}
		}
		if errors.Is(err, errHostKeyMismatch) {
			return sshBridgeResponse{
				OK:                 false,
				ErrorCode:          sshErrorHostKeyMismatch,
				Mode:               modeName,
				Error:              errHostKeyMismatch.Error(),
				HostKeyFingerprint: fp,
				HostKeyType:        kt,
			}
		}
		if isSSHAuthError(err) {
			return sshBridgeResponse{
				OK:                 false,
				ErrorCode:          sshErrorAuthFailed,
				Mode:               modeName,
				Error:              err.Error(),
				HostKeyFingerprint: fp,
				HostKeyType:        kt,
			}
		}
		return sshBridgeResponse{
			OK:                 false,
			ErrorCode:          sshErrorDialFailed,
			Mode:               modeName,
			Error:              "ssh handshake failed: " + err.Error(),
			HostKeyFingerprint: fp,
			HostKeyType:        kt,
		}
	}

	sshClient := ssh.NewClient(sshConn, chans, reqs)
	cleanupSSH := func() {
		_ = sshClient.Close()
	}

	keyInstalled := false
	keyInstallErr := ""
	if strings.TrimSpace(cfg.InstallAuthorizedKey) != "" {
		if installErr := installRemoteAuthorizedKey(sshClient, cfg.InstallAuthorizedKey, dialTimeout); installErr != nil {
			keyInstallErr = installErr.Error()
		} else {
			keyInstalled = true
		}
	}

	if direct, ok := handler.(sshDirectBridge); ok {
		return direct.openDirect(
			m,
			modeName,
			cfg,
			sshClient,
			&hostKey,
			keyInstalled,
			keyInstallErr,
			dialTimeout,
			keepaliveInterval,
		)
	}

	session, err := sshClient.NewSession()
	if err != nil {
		cleanupSSH()
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorHandshakeFailed,
			Mode:      modeName,
			Error:     "open ssh session: " + err.Error(),
		}
	}

	stdin, err := session.StdinPipe()
	if err != nil {
		_ = session.Close()
		cleanupSSH()
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorHandshakeFailed,
			Mode:      modeName,
			Error:     "ssh stdin pipe: " + err.Error(),
		}
	}
	stdout, err := session.StdoutPipe()
	if err != nil {
		_ = stdin.Close()
		_ = session.Close()
		cleanupSSH()
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorHandshakeFailed,
			Mode:      modeName,
			Error:     "ssh stdout pipe: " + err.Error(),
		}
	}
	stderrBuf := &boundedBuffer{max: defaultSSHStderrCapBytes}
	session.Stderr = stderrBuf

	var startErr error
	if starter, ok := handler.(sshSessionStarter); ok {
		startErr = starter.startSession(session, remoteCmd, cfg)
	} else {
		startErr = session.Start(remoteCmd)
	}
	if startErr != nil {
		_ = stdin.Close()
		_ = session.Close()
		cleanupSSH()
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorHandshakeFailed,
			Mode:      modeName,
			Error:     "start remote command: " + startErr.Error(),
		}
	}

	bufStdout := bufio.NewReader(stdout)
	helloRaw, err := handler.handshake(stdin, bufStdout, dialTimeout)
	if err != nil {
		_ = stdin.Close()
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
			_ = session.Signal(ssh.SIGKILL)
		}
		_ = session.Close()
		cleanupSSH()
		stderrText := strings.TrimSpace(stderrBuf.String())
		errCode, msg := handler.classifyHandshakeFailure(err, waitErr, stderrText)
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: errCode,
			Mode:      modeName,
			Error:     msg,
		}
	}

	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		_ = stdin.Close()
		_ = session.Close()
		cleanupSSH()
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorDialFailed,
			Mode:      modeName,
			Error:     "listen loopback ws: " + err.Error(),
		}
	}

	tokenRaw := make([]byte, 32)
	if _, err := rand.Read(tokenRaw); err != nil {
		_ = listener.Close()
		_ = stdin.Close()
		_ = session.Close()
		cleanupSSH()
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: sshErrorDialFailed,
			Mode:      modeName,
			Error:     "generate ws token: " + err.Error(),
		}
	}
	wsTokenStr := hex.EncodeToString(tokenRaw)
	tcpAddr := listener.Addr().(*net.TCPAddr)
	localAddr := listener.Addr().String()
	bridgeID := fmt.Sprintf("%s-%d", modeName, m.seq.Add(1))
	ctx, cancel := context.WithCancel(context.Background())

	entry := &sshBridgeEntry{
		id:        bridgeID,
		mode:      handler,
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
	return sshBridgeResponse{
		OK:                     true,
		Mode:                   modeName,
		BridgeID:               bridgeID,
		LocalPort:              tcpAddr.Port,
		LocalAddr:              localAddr,
		WSUrl:                  fmt.Sprintf("ws://%s/ws", localAddr),
		WSToken:                wsTokenStr,
		HostKeyFingerprint:     fp,
		HostKeyType:            kt,
		AuthorizedKeyInstalled: keyInstalled,
		AuthorizedKeyError:     keyInstallErr,
		Hello:                  helloRaw,
	}
}

func buildSSHAuthMethods(cfg sshOpenConfig) ([]ssh.AuthMethod, error) {
	var methods []ssh.AuthMethod
	if strings.TrimSpace(cfg.PrivateKey) != "" {
		signer, err := parseSSHSigner(cfg.PrivateKey, cfg.Passphrase)
		if err != nil {
			return nil, errors.New("invalid private key: " + err.Error())
		}
		methods = append(methods, ssh.PublicKeys(signer))
	}
	if cfg.Password != "" {
		pw := cfg.Password
		methods = append(methods, ssh.Password(pw))
		// macOS OpenSSH and many Linux PAM configs use keyboard-interactive for password prompts.
		methods = append(methods, ssh.KeyboardInteractive(func(_ string, _ string, questions []string, _ []bool) ([]string, error) {
			answers := make([]string, len(questions))
			for i := range questions {
				answers[i] = pw
			}
			return answers, nil
		}))
	}
	if len(methods) == 0 {
		return nil, errors.New("either privateKey or password is required")
	}
	return methods, nil
}

func isValidAuthorizedKeyLine(key string) bool {
	if key == "" || strings.ContainsAny(key, "\r\n") {
		return false
	}
	return strings.HasPrefix(key, "ssh-ed25519 ") ||
		strings.HasPrefix(key, "ssh-rsa ") ||
		strings.HasPrefix(key, "ecdsa-sha2-")
}

func installRemoteAuthorizedKey(client *ssh.Client, rawKey string, timeout time.Duration) error {
	key := strings.TrimSpace(rawKey)
	if !isValidAuthorizedKeyLine(key) {
		return errors.New("invalid authorized_keys public key format")
	}
	session, err := client.NewSession()
	if err != nil {
		return fmt.Errorf("open key-install session: %w", err)
	}
	defer func() {
		_ = session.Close()
	}()

	stderrBuf := &boundedBuffer{max: 1024}
	session.Stderr = stderrBuf
	session.Stdin = strings.NewReader(key + "\n")
	cmd := `sh -c 'umask 077; mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh" && touch "$HOME/.ssh/authorized_keys" && chmod 600 "$HOME/.ssh/authorized_keys" && IFS= read -r k && (grep -qxF "$k" "$HOME/.ssh/authorized_keys" 2>/dev/null || printf "%s\n" "$k" >> "$HOME/.ssh/authorized_keys")'`

	done := make(chan error, 1)
	go func() {
		done <- session.Run(cmd)
	}()
	timer := time.NewTimer(timeout)
	defer timer.Stop()
	select {
	case err := <-done:
		if err != nil {
			stderrText := strings.TrimSpace(stderrBuf.String())
			if stderrText != "" {
				return fmt.Errorf("install authorized key: %s", stderrText)
			}
			return fmt.Errorf("install authorized key: %w", err)
		}
		return nil
	case <-timer.C:
		_ = session.Close()
		return errors.New("install authorized key timed out")
	}
}
