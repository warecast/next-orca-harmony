package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"sync"
	"sync/atomic"
	"time"
)

type dialFunc func(ctx context.Context, network, address string) (net.Conn, error)

type tunnelEntry struct {
	id           string
	target       string
	listener     net.Listener
	localPort    int
	localAddr    string
	cancel       context.CancelFunc
	activeConns    atomic.Int32
	lastActivity   atomic.Int64
	lastDialErrLog atomic.Int64

	connsMu sync.Mutex
	conns   map[net.Conn]struct{}
}

func (t *tunnelEntry) touch() {
	t.lastActivity.Store(time.Now().UnixMilli())
}

func (t *tunnelEntry) trackConn(c net.Conn) {
	t.connsMu.Lock()
	t.conns[c] = struct{}{}
	t.connsMu.Unlock()
	t.activeConns.Add(1)
	t.touch()
}

func (t *tunnelEntry) untrackConn(c net.Conn) {
	t.connsMu.Lock()
	delete(t.conns, c)
	t.connsMu.Unlock()
	t.activeConns.Add(-1)
	t.touch()
}

func (t *tunnelEntry) close() {
	t.cancel()
	_ = t.listener.Close()
	t.connsMu.Lock()
	for c := range t.conns {
		_ = c.Close()
	}
	t.conns = make(map[net.Conn]struct{})
	t.connsMu.Unlock()
}

const (
	defaultMaxOpenTunnels    = 32
	defaultMaxConnsPerTunnel = 16
)

type tunnelManager struct {
	mu                sync.Mutex
	tunnels           map[string]*tunnelEntry
	maxTunnels        int
	maxConnsPerTunnel int
	seq               atomic.Uint64
	stopCh            chan struct{}
	once              sync.Once
	onDiag            func(string)
}

func newTunnelManager() *tunnelManager {
	tm := &tunnelManager{
		tunnels:           make(map[string]*tunnelEntry),
		maxTunnels:        defaultMaxOpenTunnels,
		maxConnsPerTunnel: defaultMaxConnsPerTunnel,
		stopCh:            make(chan struct{}),
	}
	go tm.reapLoop()
	return tm
}

func (tm *tunnelManager) reapLoop() {
	ticker := time.NewTicker(60 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-tm.stopCh:
			return
		case <-ticker.C:
			tm.pruneIdle(5 * time.Minute)
		}
	}
}

func (tm *tunnelManager) open(targetHostPort string, dial dialFunc) (*tunnelEntry, error) {
	if _, _, err := net.SplitHostPort(targetHostPort); err != nil {
		return nil, fmt.Errorf("invalid target host:port %q: %w", targetHostPort, err)
	}

	if tm.maxTunnels > 0 {
		tm.mu.Lock()
		full := len(tm.tunnels) >= tm.maxTunnels
		tm.mu.Unlock()
		if full {
			tm.pruneIdle(30 * time.Second)
			tm.mu.Lock()
			stillFull := len(tm.tunnels) >= tm.maxTunnels
			tm.mu.Unlock()
			if stillFull {
				return nil, errors.New("too many open tunnels")
			}
		}
	}

	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return nil, fmt.Errorf("listen loopback: %w", err)
	}

	tcpAddr, ok := ln.Addr().(*net.TCPAddr)
	if !ok {
		_ = ln.Close()
		return nil, errors.New("unexpected non-TCP listener address")
	}

	ctx, cancel := context.WithCancel(context.Background())
	id := fmt.Sprintf("tun-%d", tm.seq.Add(1))
	entry := &tunnelEntry{
		id:        id,
		target:    targetHostPort,
		listener:  ln,
		localPort: tcpAddr.Port,
		localAddr: tcpAddr.String(),
		cancel:    cancel,
		conns:     make(map[net.Conn]struct{}),
	}
	entry.touch()

	tm.mu.Lock()
	if tm.maxTunnels > 0 && len(tm.tunnels) >= tm.maxTunnels {
		tm.mu.Unlock()
		cancel()
		_ = ln.Close()
		return nil, errors.New("too many open tunnels")
	}
	tm.tunnels[id] = entry
	tm.mu.Unlock()

	go tm.acceptLoop(ctx, entry, dial)
	return entry, nil
}

func (tm *tunnelManager) acceptLoop(ctx context.Context, entry *tunnelEntry, dial dialFunc) {
	for {
		localConn, err := entry.listener.Accept()
		if err != nil {
			return
		}
		if tm.maxConnsPerTunnel > 0 && int(entry.activeConns.Load()) >= tm.maxConnsPerTunnel {
			_ = localConn.Close()
			continue
		}
		go tm.pipeConnection(ctx, entry, localConn, dial)
	}
}

func tuneTCPConn(c net.Conn) {
	if c == nil {
		return
	}
	if nd, ok := c.(interface{ SetNoDelay(bool) error }); ok {
		_ = nd.SetNoDelay(true)
	}
	if ka, ok := c.(interface{ SetKeepAlive(bool) error }); ok {
		_ = ka.SetKeepAlive(true)
	}
	if kap, ok := c.(interface{ SetKeepAlivePeriod(time.Duration) error }); ok {
		_ = kap.SetKeepAlivePeriod(30 * time.Second)
	}
}

func dialTarget(ctx context.Context, dial dialFunc, target string) (net.Conn, error) {
	host, _, err := net.SplitHostPort(target)
	if err != nil {
		return nil, err
	}
	if ip := net.ParseIP(host); ip != nil {
		network := "tcp6"
		if ip.To4() != nil {
			network = "tcp4"
		}
		dialCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
		defer cancel()
		return dial(dialCtx, network, target)
	}

	dialCtx4, cancel4 := context.WithTimeout(ctx, 8*time.Second)
	conn, err4 := dial(dialCtx4, "tcp4", target)
	cancel4()
	if err4 == nil {
		return conn, nil
	}
	if ctx.Err() != nil {
		return nil, err4
	}

	dialCtx, cancel := context.WithTimeout(ctx, 6*time.Second)
	defer cancel()
	conn, err = dial(dialCtx, "tcp", target)
	if err != nil {
		return nil, fmt.Errorf("tcp4: %v; tcp: %w", err4, err)
	}
	return conn, nil
}

func (tm *tunnelManager) logDialFailure(entry *tunnelEntry, err error) {
	now := time.Now().UnixMilli()
	prev := entry.lastDialErrLog.Load()
	if prev != 0 && now-prev < 2000 {
		return
	}
	if !entry.lastDialErrLog.CompareAndSwap(prev, now) {
		return
	}
	msg := fmt.Sprintf("tunnel %s dial %s failed: %v", entry.id, entry.target, err)
	if tm.onDiag != nil {
		tm.onDiag(msg)
		return
	}
	bridge.noteDiag(msg)
}

func (tm *tunnelManager) pipeConnection(ctx context.Context, entry *tunnelEntry, localConn net.Conn, dial dialFunc) {
	tuneTCPConn(localConn)
	entry.trackConn(localConn)
	defer func() {
		_ = localConn.Close()
		entry.untrackConn(localConn)
	}()

	remoteConn, err := dialTarget(ctx, dial, entry.target)
	if err != nil {
		tm.logDialFailure(entry, err)
		return
	}
	tuneTCPConn(remoteConn)

	entry.trackConn(remoteConn)
	defer func() {
		_ = remoteConn.Close()
		entry.untrackConn(remoteConn)
	}()

	done := make(chan struct{}, 2)
	go func() {
		_, _ = io.Copy(remoteConn, localConn)
		if tc, ok := remoteConn.(interface{ CloseWrite() error }); ok {
			_ = tc.CloseWrite()
		}
		done <- struct{}{}
	}()
	go func() {
		_, _ = io.Copy(localConn, remoteConn)
		if tc, ok := localConn.(interface{ CloseWrite() error }); ok {
			_ = tc.CloseWrite()
		}
		done <- struct{}{}
	}()

	select {
	case <-done:
		entry.touch()
	case <-ctx.Done():
	}
}

func (tm *tunnelManager) closeTunnel(id string) bool {
	tm.mu.Lock()
	entry, ok := tm.tunnels[id]
	if ok {
		delete(tm.tunnels, id)
	}
	tm.mu.Unlock()
	if ok {
		entry.close()
	}
	return ok
}

func (tm *tunnelManager) pruneIdle(maxIdle time.Duration) int {
	cutoff := time.Now().Add(-maxIdle).UnixMilli()
	var stale []*tunnelEntry

	tm.mu.Lock()
	for id, entry := range tm.tunnels {
		if entry.activeConns.Load() == 0 && entry.lastActivity.Load() < cutoff {
			stale = append(stale, entry)
			delete(tm.tunnels, id)
		}
	}
	tm.mu.Unlock()

	for _, entry := range stale {
		entry.close()
	}
	return len(stale)
}

func (tm *tunnelManager) closeAll() {
	tm.mu.Lock()
	entries := make([]*tunnelEntry, 0, len(tm.tunnels))
	for id, entry := range tm.tunnels {
		entries = append(entries, entry)
		delete(tm.tunnels, id)
	}
	tm.mu.Unlock()

	for _, entry := range entries {
		entry.close()
	}
}
