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
	activeConns  atomic.Int32
	lastActivity atomic.Int64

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

type tunnelManager struct {
	mu      sync.Mutex
	tunnels map[string]*tunnelEntry
	seq     atomic.Uint64
	stopCh  chan struct{}
	once    sync.Once
}

func newTunnelManager() *tunnelManager {
	tm := &tunnelManager{
		tunnels: make(map[string]*tunnelEntry),
		stopCh:  make(chan struct{}),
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
		go tm.pipeConnection(ctx, entry, localConn, dial)
	}
}

func (tm *tunnelManager) pipeConnection(ctx context.Context, entry *tunnelEntry, localConn net.Conn, dial dialFunc) {
	entry.trackConn(localConn)
	defer func() {
		_ = localConn.Close()
		entry.untrackConn(localConn)
	}()

	dialCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
	remoteConn, err := dial(dialCtx, "tcp", entry.target)
	cancel()
	if err != nil {
		return
	}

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
