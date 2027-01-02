package main

/*
#include <stdlib.h>

typedef void (*orca_tsnet_event_cb)(const char* json_event);

static void invoke_orca_tsnet_event_cb(orca_tsnet_event_cb cb, const char* json_event) {
	if (cb != NULL) {
		cb(json_event);
	}
}
*/
import "C"

import (
	"context"
	"encoding/json"
	"fmt"
	"net"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"runtime/debug"
	"strings"
	"sync"
	"time"
	"unsafe"

	"tailscale.com/client/local"
	"tailscale.com/ipn"
	"tailscale.com/net/netns"
	"tailscale.com/tsnet"
	_ "golang.org/x/crypto/x509roots/fallback"
)

type startConfig struct {
	StateDir   string   `json:"stateDir"`
	Hostname   string   `json:"hostname"`
	AuthKey    string   `json:"authKey,omitempty"`
	ControlURL string   `json:"controlUrl,omitempty"`
	Ephemeral  bool     `json:"ephemeral,omitempty"`
	DNSServers []string `json:"dnsServers,omitempty"`
	HTTPProxy  string   `json:"httpProxy,omitempty"`
	NoProxy    string   `json:"noProxy,omitempty"`
}

type networkUpdatePayload struct {
	DNSServers []string `json:"dnsServers"`
	Online     bool     `json:"online"`
	Bearer     string   `json:"bearer"`
	HTTPProxy  string   `json:"httpProxy,omitempty"`
	NoProxy    string   `json:"noProxy,omitempty"`
}

type peerSnapshot struct {
	ID           string   `json:"id"`
	HostName     string   `json:"hostName"`
	DNSName      string   `json:"dnsName"`
	TailscaleIPs []string `json:"tailscaleIps"`
	Online       bool     `json:"online"`
	OS           string   `json:"os"`
}

type statusSnapshot struct {
	State        string         `json:"state"`
	BackendState string         `json:"backendState"`
	AuthURL      string         `json:"authUrl,omitempty"`
	SelfIP       string         `json:"selfIp,omitempty"`
	SelfDNSName  string         `json:"selfDnsName,omitempty"`
	TailnetName  string         `json:"tailnetName,omitempty"`
	Hostname     string         `json:"hostname,omitempty"`
	Peers        []peerSnapshot `json:"peers,omitempty"`
	Error        string         `json:"error,omitempty"`
}

type bridgeResponse struct {
	OK        bool            `json:"ok"`
	Error     string          `json:"error,omitempty"`
	Status    *statusSnapshot `json:"status,omitempty"`
	TunnelID  string          `json:"tunnelId,omitempty"`
	LocalPort int             `json:"localPort,omitempty"`
	LocalAddr string          `json:"localAddr,omitempty"`
}

type tsnetBridge struct {
	mu           sync.Mutex
	server       *tsnet.Server
	localClient  *local.Client
	watchCancel  context.CancelFunc
	tunnels     *tunnelManager
	sshBridges  *sshBridgeManager
	state        string
	backendState string
	authURL      string
	selfIP       string
	selfDNSName  string
	tailnetName  string
	hostname     string
	lastError     string
	networkKnown  bool
	networkOnline bool
	networkBearer string

	proxyMu       sync.Mutex
	proxyApplied  bool
	lastHTTPProxy string
	lastNoProxy   string

	cbMu    sync.RWMutex
	eventCb C.orca_tsnet_event_cb
}

var bridge = &tsnetBridge{
	tunnels:       newTunnelManager(),
	sshBridges:    newSSHBridgeManager(),
	state:         "stopped",
	networkOnline: true,
}

func init() {
	debug.SetMemoryLimit(48 << 20)
	debug.SetGCPercent(50)
	netns.SetEnabled(false)
	installOHOSResolver()
}

func main() {}

func marshalCString(v any) *C.char {
	data, err := json.Marshal(v)
	if err != nil {
		fallback := fmt.Sprintf(`{"ok":false,"error":%q}`, err.Error())
		return C.CString(fallback)
	}
	return C.CString(string(data))
}

func (b *tsnetBridge) emitEventLocked() {
	snap := b.snapshotLocked(nil)
	b.cbMu.RLock()
	cb := b.eventCb
	b.cbMu.RUnlock()
	if cb == nil {
		return
	}
	data, err := json.Marshal(snap)
	if err != nil {
		return
	}
	go func(payload string) {
		cstr := C.CString(payload)
		defer C.free(unsafe.Pointer(cstr))
		C.invoke_orca_tsnet_event_cb(cb, cstr)
	}(string(data))
}

func (b *tsnetBridge) snapshotLocked(peers []peerSnapshot) statusSnapshot {
	return statusSnapshot{
		State:        b.state,
		BackendState: b.backendState,
		AuthURL:      b.authURL,
		SelfIP:       b.selfIP,
		SelfDNSName:  b.selfDNSName,
		TailnetName:  b.tailnetName,
		Hostname:     b.hostname,
		Peers:        peers,
		Error:        b.lastError,
	}
}

func mapBackendState(backendState string) string {
	switch backendState {
	case "Running":
		return "running"
	case "NeedsLogin", "NeedsMachineAuth":
		return "needs-login"
	case "Starting":
		return "starting"
	case "Stopped", "NoState":
		return "stopped"
	default:
		if backendState == "" {
			return "starting"
		}
		return "starting"
	}
}

func (b *tsnetBridge) start(cfg startConfig) statusSnapshot {
	b.mu.Lock()
	if b.server != nil {
		snap := b.snapshotLocked(nil)
		b.mu.Unlock()
		return snap
	}

	stateDir := strings.TrimSpace(cfg.StateDir)
	if stateDir == "" {
		stateDir = "/data/storage/el2/base/haps/entry/files/tailscale"
	}
	cacheDir := filepath.Join(stateDir, "cache")
	tmpDir := filepath.Join(stateDir, "tmp")
	_ = os.MkdirAll(stateDir, 0o700)
	_ = os.MkdirAll(cacheDir, 0o700)
	_ = os.MkdirAll(tmpDir, 0o700)
	_ = os.Setenv("STATE_DIRECTORY", stateDir)
	_ = os.Setenv("HOME", stateDir)
	_ = os.Setenv("XDG_CACHE_HOME", cacheDir)
	_ = os.Setenv("XDG_CONFIG_HOME", stateDir)
	_ = os.Setenv("XDG_DATA_HOME", stateDir)
	_ = os.Setenv("TMPDIR", tmpDir)
	if len(cfg.DNSServers) > 0 {
		setOHOSDNSServers(cfg.DNSServers)
	}
	b.applyProxyEnv(cfg.HTTPProxy, cfg.NoProxy)

	hostname := strings.TrimSpace(cfg.Hostname)
	if hostname == "" {
		hostname = "orca-harmony"
	}

	srv := &tsnet.Server{
		Dir:        stateDir,
		Hostname:   hostname,
		AuthKey:    strings.TrimSpace(cfg.AuthKey),
		ControlURL: strings.TrimSpace(cfg.ControlURL),
		Ephemeral:  cfg.Ephemeral,
		SystemDial: (&net.Dialer{Timeout: 10 * time.Second, KeepAlive: 30 * time.Second}).DialContext,
		Logf: func(format string, args ...any) {
			msg := fmt.Sprintf(format, args...)
			lower := strings.ToLower(msg)
			if strings.Contains(lower, "control") || strings.Contains(lower, "err") ||
				strings.Contains(lower, "login") || strings.Contains(lower, "dns") ||
				strings.Contains(lower, "timeout") || strings.Contains(lower, "fail") {
				b.noteDiag(msg)
			}
		},
		UserLogf: func(format string, args ...any) {
			b.noteDiag(fmt.Sprintf(format, args...))
		},
	}

	b.server = srv
	b.hostname = hostname
	b.state = "starting"
	b.backendState = "Starting"
	b.authURL = ""
	b.lastError = ""
	b.emitEventLocked()
	b.mu.Unlock()

	if err := b.startServerSafe(srv); err != nil {
		b.mu.Lock()
		b.server = nil
		b.localClient = nil
		b.state = "error"
		b.lastError = err.Error()
		b.emitEventLocked()
		snap := b.snapshotLocked(nil)
		b.mu.Unlock()
		return snap
	}

	lc, err := srv.LocalClient()
	if err != nil {
		_ = srv.Close()
		b.mu.Lock()
		b.server = nil
		b.localClient = nil
		b.state = "error"
		b.lastError = err.Error()
		b.emitEventLocked()
		snap := b.snapshotLocked(nil)
		b.mu.Unlock()
		return snap
	}

	watchCtx, watchCancel := context.WithCancel(context.Background())

	b.mu.Lock()
	b.localClient = lc
	b.watchCancel = watchCancel
	snap := b.snapshotLocked(nil)
	b.mu.Unlock()

	go b.watchLoop(watchCtx, lc)
	return snap
}

func (b *tsnetBridge) startServerSafe(srv *tsnet.Server) (err error) {
	defer func() {
		if r := recover(); r != nil {
			stack := string(debug.Stack())
			b.noteDiag(fmt.Sprintf("PANIC in srv.Start: %v\n%s", r, stack))
			err = fmt.Errorf("tsnet panic: %v", r)
		}
	}()
	return srv.Start()
}

var (
	tskeyRedactRe  = regexp.MustCompile(`tskey-[A-Za-z0-9_-]+`)
	bearerRedactRe = regexp.MustCompile(`(?i)Bearer\s+\S+`)
	urlUserInfoRe  = regexp.MustCompile(`://[^@\s/]+@`)
	querySecretRe  = regexp.MustCompile(`(?i)(authkey|token|password|secret)=[^\s&]+`)
)

func sanitizeProxyForLog(raw string) string {
	u, err := url.Parse(strings.TrimSpace(raw))
	if err != nil || u.Scheme == "" || u.Host == "" {
		return "<redacted-proxy>"
	}
	u.User = nil
	return u.String()
}

func redactDiagLog(msg string) string {
	out := tskeyRedactRe.ReplaceAllString(msg, "tskey-[REDACTED]")
	out = bearerRedactRe.ReplaceAllString(out, "Bearer [REDACTED]")
	out = urlUserInfoRe.ReplaceAllString(out, "://[REDACTED]@")
	out = querySecretRe.ReplaceAllString(out, "$1=[REDACTED]")
	return out
}

func (b *tsnetBridge) applyProxyEnv(httpProxy string, noProxy string) {
	p := strings.TrimSpace(httpProxy)
	np := strings.TrimSpace(noProxy)
	b.proxyMu.Lock()
	if b.proxyApplied && p == b.lastHTTPProxy && np == b.lastNoProxy {
		b.proxyMu.Unlock()
		return
	}
	b.proxyApplied = true
	b.lastHTTPProxy = p
	b.lastNoProxy = np
	b.proxyMu.Unlock()

	if p != "" {
		_ = os.Setenv("HTTP_PROXY", p)
		_ = os.Setenv("HTTPS_PROXY", p)
		_ = os.Setenv("ALL_PROXY", p)
		if np != "" {
			_ = os.Setenv("NO_PROXY", np)
		} else {
			_ = os.Unsetenv("NO_PROXY")
		}
		b.noteDiag("proxy configured: " + sanitizeProxyForLog(p))
	} else {
		_ = os.Unsetenv("HTTP_PROXY")
		_ = os.Unsetenv("HTTPS_PROXY")
		_ = os.Unsetenv("ALL_PROXY")
		_ = os.Unsetenv("NO_PROXY")
	}
}

func (b *tsnetBridge) noteDiag(msg string) {
	b.cbMu.RLock()
	cb := b.eventCb
	b.cbMu.RUnlock()
	if cb == nil {
		return
	}
	payload, err := json.Marshal(map[string]string{"log": redactDiagLog(msg)})
	if err != nil {
		return
	}
	go func(s string) {
		cstr := C.CString(s)
		defer C.free(unsafe.Pointer(cstr))
		C.invoke_orca_tsnet_event_cb(cb, cstr)
	}(string(payload))
}

func (b *tsnetBridge) watchLoop(ctx context.Context, lc *local.Client) {
	defer func() {
		if r := recover(); r != nil {
			stack := string(debug.Stack())
			b.noteDiag(fmt.Sprintf("PANIC in watchLoop: %v\n%s", r, stack))
			b.mu.Lock()
			b.state = "error"
			b.lastError = fmt.Sprintf("tsnet watch panic: %v", r)
			b.emitEventLocked()
			b.mu.Unlock()
		}
	}()
	watcher, err := lc.WatchIPNBus(ctx, ipn.NotifyInitialState|ipn.NotifyNoPrivateKeys)
	if err != nil {
		if ctx.Err() != nil {
			return
		}
		b.mu.Lock()
		b.state = "error"
		b.lastError = err.Error()
		b.emitEventLocked()
		b.mu.Unlock()
		return
	}
	defer watcher.Close()

	startedAt := time.Now()
	var loginRequestedAt time.Time
	for {
		n, err := watcher.Next()
		if err != nil {
			if ctx.Err() != nil {
				return
			}
			b.mu.Lock()
			if b.server != nil {
				b.state = "error"
				b.lastError = err.Error()
				b.emitEventLocked()
			}
			b.mu.Unlock()
			return
		}

		changed := false
		b.mu.Lock()
		if n.State != nil {
			bs := n.State.String()
			mapped := mapBackendState(bs)
			if bs != b.backendState || mapped != b.state {
				b.backendState = bs
				b.state = mapped
				changed = true
			}
			if mapped == "running" {
				if b.authURL != "" {
					b.authURL = ""
					changed = true
				}
				if b.lastError != "" {
					b.lastError = ""
					changed = true
				}
			}
		}
		if n.ErrMessage != nil && *n.ErrMessage != "" && b.state != "running" {
			if b.lastError != *n.ErrMessage {
				b.lastError = *n.ErrMessage
				changed = true
			}
		}
		if n.BrowseToURL != nil && *n.BrowseToURL != "" {
			if b.authURL != *n.BrowseToURL {
				b.authURL = *n.BrowseToURL
				changed = true
			}
			if b.state != "running" && b.state != "needs-login" {
				b.state = "needs-login"
				changed = true
			}
		}
		if changed {
			b.emitEventLocked()
		}
		isRunning := b.state == "running"
		needSelfInfo := isRunning && (b.selfIP == "" || b.tailnetName == "")
		needInteractiveLogin := !isRunning &&
			(b.backendState == "NeedsLogin" || b.backendState == "Stopped") &&
			b.authURL == "" &&
			time.Since(startedAt) > 6*time.Second &&
			(loginRequestedAt.IsZero() || time.Since(loginRequestedAt) > 8*time.Second)
		if needInteractiveLogin {
			loginRequestedAt = time.Now()
		}
		b.mu.Unlock()

		if needSelfInfo {
			go b.refreshSelfInfo(ctx, lc)
		}

		if needInteractiveLogin {
			go func() {
				loginCtx, cancel := context.WithTimeout(ctx, 15*time.Second)
				defer cancel()
				if err := lc.StartLoginInteractive(loginCtx); err != nil && ctx.Err() == nil {
					b.mu.Lock()
					if b.state != "running" && b.authURL == "" {
						b.lastError = err.Error()
						b.emitEventLocked()
					}
					b.mu.Unlock()
				}
			}()
		}
	}
}

func (b *tsnetBridge) refreshSelfInfo(ctx context.Context, lc *local.Client) {
	statusCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	st, err := lc.StatusWithoutPeers(statusCtx)
	if err != nil || st == nil {
		return
	}
	b.mu.Lock()
	changed := false
	if st.Self != nil {
		if len(st.Self.TailscaleIPs) > 0 {
			ip := st.Self.TailscaleIPs[0].String()
			if ip != b.selfIP {
				b.selfIP = ip
				changed = true
			}
		}
		dns := strings.TrimSuffix(st.Self.DNSName, ".")
		if dns != b.selfDNSName {
			b.selfDNSName = dns
			changed = true
		}
	}
	if st.CurrentTailnet != nil && st.CurrentTailnet.Name != b.tailnetName {
		b.tailnetName = st.CurrentTailnet.Name
		changed = true
	}
	if changed {
		b.emitEventLocked()
	}
	b.mu.Unlock()
}

func (b *tsnetBridge) stop() {
	b.mu.Lock()
	cancel := b.watchCancel
	srv := b.server
	b.watchCancel = nil
	b.server = nil
	b.localClient = nil
	b.state = "stopped"
	b.backendState = "Stopped"
	b.authURL = ""
	b.lastError = ""
	b.emitEventLocked()
	b.mu.Unlock()

	b.tunnels.closeAll()
	b.sshBridges.closeAll()
	if cancel != nil {
		cancel()
	}
	if srv != nil {
		_ = srv.Close()
	}
}

func (b *tsnetBridge) logout() error {
	b.mu.Lock()
	lc := b.localClient
	b.mu.Unlock()

	b.tunnels.closeAll()
	if lc == nil {
		return nil
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	if err := lc.Logout(ctx); err != nil {
		return err
	}

	b.mu.Lock()
	b.selfIP = ""
	b.selfDNSName = ""
	b.tailnetName = ""
	b.authURL = ""
	b.state = "needs-login"
	b.backendState = "NeedsLogin"
	b.emitEventLocked()
	b.mu.Unlock()
	return nil
}

func (b *tsnetBridge) status() statusSnapshot {
	b.mu.Lock()
	lc := b.localClient
	b.mu.Unlock()

	var peers []peerSnapshot
	if lc != nil {
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		st, err := lc.Status(ctx)
		cancel()
		if err == nil && st != nil {
			b.mu.Lock()
			if st.BackendState != "" {
				b.backendState = st.BackendState
				b.state = mapBackendState(st.BackendState)
			}
			if st.AuthURL != "" {
				b.authURL = st.AuthURL
			} else if b.state == "running" {
				b.authURL = ""
			}
			if st.Self != nil {
				if len(st.Self.TailscaleIPs) > 0 {
					b.selfIP = st.Self.TailscaleIPs[0].String()
				}
				b.selfDNSName = strings.TrimSuffix(st.Self.DNSName, ".")
			}
			if st.CurrentTailnet != nil {
				b.tailnetName = st.CurrentTailnet.Name
			}
			b.mu.Unlock()

			peers = make([]peerSnapshot, 0, len(st.Peer))
			for _, p := range st.Peer {
				ips := make([]string, 0, len(p.TailscaleIPs))
				for _, ip := range p.TailscaleIPs {
					ips = append(ips, ip.String())
				}
				peers = append(peers, peerSnapshot{
					ID:           string(p.ID),
					HostName:     p.HostName,
					DNSName:      strings.TrimSuffix(p.DNSName, "."),
					TailscaleIPs: ips,
					Online:       p.Online,
					OS:           p.OS,
				})
			}
		}
	}

	b.mu.Lock()
	snap := b.snapshotLocked(peers)
	b.mu.Unlock()
	return snap
}

func (b *tsnetBridge) recordNetworkUpdate(online bool, bearer string) {
	b.mu.Lock()
	b.networkKnown = true
	b.networkOnline = online
	b.networkBearer = strings.TrimSpace(bearer)
	b.mu.Unlock()
}

func (b *tsnetBridge) shouldRebindOnForeground() bool {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.networkKnown && !b.networkOnline {
		b.networkOnline = true
		return true
	}
	return b.state != "running"
}

func (b *tsnetBridge) onForegroundResume() {
	rebind := b.shouldRebindOnForeground()
	b.triggerNetworkRecheck(true, rebind)
}

func (b *tsnetBridge) triggerNetworkRecheck(online bool, forceRebind bool) {
	b.mu.Lock()
	srv := b.server
	lc := b.localClient
	b.mu.Unlock()
	if srv == nil && lc == nil {
		return
	}
	go func() {
		if srv != nil {
			if sys := srv.Sys(); sys != nil {
				if nm, ok := sys.NetMon.GetOK(); ok && nm != nil {
					if forceRebind || !online {
						nm.InjectEvent()
					} else {
						nm.Poll()
					}
				}
				if ms, ok := sys.MagicSock.GetOK(); ok && ms != nil {
					ms.SetNetworkUp(online)
					if online && forceRebind {
						ms.Rebind()
					}
				}
			}
		}
		if !online || lc == nil {
			return
		}
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		if forceRebind {
			_, _ = lc.CurrentDERPMap(ctx)
		}
		_, _ = lc.StatusWithoutPeers(ctx)
	}()
}

//export orca_tsnet_set_callback
func orca_tsnet_set_callback(cb unsafe.Pointer) {
	bridge.cbMu.Lock()
	bridge.eventCb = C.orca_tsnet_event_cb(cb)
	bridge.cbMu.Unlock()
}

//export orca_tsnet_start
func orca_tsnet_start(configJSON *C.char) (ret *C.char) {
	defer func() {
		if r := recover(); r != nil {
			stack := string(debug.Stack())
			bridge.noteDiag(fmt.Sprintf("PANIC in orca_tsnet_start: %v\n%s", r, stack))
			ret = marshalCString(bridgeResponse{OK: false, Error: fmt.Sprintf("tsnet start panic: %v", r)})
		}
	}()
	var cfg startConfig
	if configJSON != nil {
		raw := C.GoString(configJSON)
		if strings.TrimSpace(raw) != "" {
			if err := json.Unmarshal([]byte(raw), &cfg); err != nil {
				return marshalCString(bridgeResponse{OK: false, Error: "invalid config json: " + err.Error()})
			}
		}
	}
	snap := bridge.start(cfg)
	ok := snap.State != "error"
	return marshalCString(bridgeResponse{OK: ok, Error: snap.Error, Status: &snap})
}

//export orca_tsnet_stop
func orca_tsnet_stop() *C.char {
	bridge.stop()
	snap := bridge.status()
	return marshalCString(bridgeResponse{OK: true, Status: &snap})
}

//export orca_tsnet_logout
func orca_tsnet_logout() *C.char {
	if err := bridge.logout(); err != nil {
		return marshalCString(bridgeResponse{OK: false, Error: err.Error()})
	}
	snap := bridge.status()
	return marshalCString(bridgeResponse{OK: true, Status: &snap})
}

//export orca_tsnet_status
func orca_tsnet_status() *C.char {
	snap := bridge.status()
	return marshalCString(bridgeResponse{OK: true, Status: &snap})
}

//export orca_tsnet_open_tunnel
func orca_tsnet_open_tunnel(targetHostPort *C.char) *C.char {
	if targetHostPort == nil {
		return marshalCString(bridgeResponse{OK: false, Error: "targetHostPort is required"})
	}
	target := strings.TrimSpace(C.GoString(targetHostPort))
	bridge.mu.Lock()
	srv := bridge.server
	state := bridge.state
	bridge.mu.Unlock()

	if srv == nil || state != "running" {
		return marshalCString(bridgeResponse{OK: false, Error: "embedded tailscale is not running"})
	}

	entry, err := bridge.tunnels.open(target, srv.Dial)
	if err != nil {
		return marshalCString(bridgeResponse{OK: false, Error: err.Error()})
	}
	return marshalCString(bridgeResponse{
		OK:        true,
		TunnelID:  entry.id,
		LocalPort: entry.localPort,
		LocalAddr: entry.localAddr,
	})
}

//export orca_tsnet_close_tunnel
func orca_tsnet_close_tunnel(tunnelID *C.char) *C.char {
	if tunnelID == nil {
		return marshalCString(bridgeResponse{OK: false, Error: "tunnelId is required"})
	}
	bridge.tunnels.closeTunnel(strings.TrimSpace(C.GoString(tunnelID)))
	return marshalCString(bridgeResponse{OK: true})
}

//export orca_tsnet_update_network
func orca_tsnet_update_network(networkJSON *C.char) *C.char {
	var payload networkUpdatePayload
	if networkJSON != nil {
		raw := strings.TrimSpace(C.GoString(networkJSON))
		if raw != "" {
			if err := json.Unmarshal([]byte(raw), &payload); err != nil {
				return marshalCString(bridgeResponse{OK: false, Error: "invalid network json: " + err.Error()})
			}
		}
	}
	if len(payload.DNSServers) > 0 {
		setOHOSDNSServers(payload.DNSServers)
	}
	bridge.applyProxyEnv(payload.HTTPProxy, payload.NoProxy)
	bridge.recordNetworkUpdate(payload.Online, payload.Bearer)
	bridge.triggerNetworkRecheck(payload.Online, payload.Online)
	return marshalCString(bridgeResponse{OK: true})
}

//export orca_tsnet_set_foreground
func orca_tsnet_set_foreground(foreground C.int) *C.char {
	if foreground == 0 {
		bridge.tunnels.pruneIdle(30 * time.Second)
	} else {
		bridge.onForegroundResume()
	}
	return marshalCString(bridgeResponse{OK: true})
}

func resolveSSHDialFunc(dialVia string) (dialFunc, string, string) {
	mode := strings.ToLower(strings.TrimSpace(dialVia))
	if mode == "tailscale" {
		bridge.mu.Lock()
		srv := bridge.server
		state := bridge.state
		bridge.mu.Unlock()
		if srv == nil || state != "running" {
			return nil, sshErrorTailscaleNotRun, "embedded tailscale is not running"
		}
		return srv.Dial, "", ""
	}
	if mode == "" || mode == "direct" {
		dialer := &net.Dialer{Timeout: defaultSSHDialTimeoutMs * time.Millisecond, KeepAlive: 30 * time.Second}
		return dialer.DialContext, "", ""
	}
	return nil, sshErrorInvalidConfig, "invalid dialVia: " + dialVia
}

func openSSHBridgeJSON(configJSON *C.char, defaultMode string) sshBridgeResponse {
	if configJSON == nil {
		return sshBridgeResponse{OK: false, ErrorCode: sshErrorInvalidConfig, Error: "configJSON is required"}
	}
	var cfg sshOpenConfig
	raw := strings.TrimSpace(C.GoString(configJSON))
	if err := json.Unmarshal([]byte(raw), &cfg); err != nil {
		return sshBridgeResponse{OK: false, ErrorCode: sshErrorInvalidConfig, Error: "invalid config json: " + err.Error()}
	}
	if strings.TrimSpace(cfg.Mode) == "" && defaultMode != "" {
		cfg.Mode = defaultMode
	}
	dial, errCode, errMsg := resolveSSHDialFunc(cfg.DialVia)
	if errCode != "" {
		return sshBridgeResponse{
			OK:        false,
			ErrorCode: errCode,
			Mode:      strings.ToLower(strings.TrimSpace(cfg.Mode)),
			Error:     errMsg,
		}
	}
	return bridge.sshBridges.open(cfg, dial)
}

//export orca_ssh_generate_keypair
func orca_ssh_generate_keypair() (ret *C.char) {
	defer func() {
		if r := recover(); r != nil {
			stack := string(debug.Stack())
			bridge.noteDiag(fmt.Sprintf("PANIC in orca_ssh_generate_keypair: %v\n%s", r, stack))
			ret = marshalCString(sshKeypairResponse{OK: false, Error: fmt.Sprintf("ssh keygen panic: %v", r)})
		}
	}()
	return marshalCString(generateSSHKeypair())
}

//export orca_ssh_open_bridge
func orca_ssh_open_bridge(configJSON *C.char) (ret *C.char) {
	defer func() {
		if r := recover(); r != nil {
			stack := string(debug.Stack())
			bridge.noteDiag(fmt.Sprintf("PANIC in orca_ssh_open_bridge: %v\n%s", r, stack))
			ret = marshalCString(sshBridgeResponse{OK: false, ErrorCode: sshErrorDialFailed, Error: fmt.Sprintf("ssh open panic: %v", r)})
		}
	}()
	return marshalCString(openSSHBridgeJSON(configJSON, ""))
}

//export orca_ssh_close_bridge
func orca_ssh_close_bridge(bridgeID *C.char) (ret *C.char) {
	defer func() {
		if r := recover(); r != nil {
			stack := string(debug.Stack())
			bridge.noteDiag(fmt.Sprintf("PANIC in orca_ssh_close_bridge: %v\n%s", r, stack))
			ret = marshalCString(bridgeResponse{OK: false, Error: fmt.Sprintf("ssh close panic: %v", r)})
		}
	}()
	if bridgeID == nil {
		return marshalCString(bridgeResponse{OK: false, Error: "bridgeId is required"})
	}
	bridge.sshBridges.closeBridge(strings.TrimSpace(C.GoString(bridgeID)))
	return marshalCString(bridgeResponse{OK: true})
}

func gitReadSSHJSON(reqJSON *C.char) sshGitReadResponse {
	if reqJSON == nil {
		return sshGitReadResponse{
			OK:        false,
			ErrorCode: gitReadErrorInvalidConfig,
			Error:     "requestJSON is required",
		}
	}
	var req sshGitReadRequest
	raw := strings.TrimSpace(C.GoString(reqJSON))
	if err := json.Unmarshal([]byte(raw), &req); err != nil {
		return sshGitReadResponse{
			OK:        false,
			ErrorCode: gitReadErrorInvalidConfig,
			Error:     "invalid request json: " + err.Error(),
		}
	}
	return bridge.sshBridges.gitRead(req)
}

//export orca_ssh_git_read
func orca_ssh_git_read(reqJSON *C.char) (ret *C.char) {
	defer func() {
		if r := recover(); r != nil {
			stack := string(debug.Stack())
			bridge.noteDiag(fmt.Sprintf("PANIC in orca_ssh_git_read: %v\n%s", r, stack))
			ret = marshalCString(sshGitReadResponse{
				OK:        false,
				ErrorCode: gitReadErrorExecFailed,
				Error:     fmt.Sprintf("ssh git read panic: %v", r),
			})
		}
	}()
	return marshalCString(gitReadSSHJSON(reqJSON))
}

//export orca_herdr_generate_keypair
func orca_herdr_generate_keypair() *C.char {
	return orca_ssh_generate_keypair()
}

//export orca_herdr_open_bridge
func orca_herdr_open_bridge(configJSON *C.char) (ret *C.char) {
	defer func() {
		if r := recover(); r != nil {
			stack := string(debug.Stack())
			bridge.noteDiag(fmt.Sprintf("PANIC in orca_herdr_open_bridge: %v\n%s", r, stack))
			ret = marshalCString(herdrBridgeResponse{OK: false, ErrorCode: herdrErrorDialFailed, Error: fmt.Sprintf("herdr open panic: %v", r)})
		}
	}()
	return marshalCString(openSSHBridgeJSON(configJSON, sshModeHerdr))
}

//export orca_herdr_close_bridge
func orca_herdr_close_bridge(bridgeID *C.char) *C.char {
	return orca_ssh_close_bridge(bridgeID)
}

//export orca_tsnet_free_string
func orca_tsnet_free_string(ptr *C.char) {
	if ptr != nil {
		C.free(unsafe.Pointer(ptr))
	}
}
