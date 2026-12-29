package main

import (
	"context"
	"errors"
	"io"
	"net"
	"strings"
	"sync"
	"testing"
	"time"
)

type tunableConn struct {
	net.Conn
	noDelay         bool
	keepAlive       bool
	keepAlivePeriod time.Duration
}

func (c *tunableConn) SetNoDelay(v bool) error {
	c.noDelay = v
	return nil
}

func (c *tunableConn) SetKeepAlive(v bool) error {
	c.keepAlive = v
	return nil
}

func (c *tunableConn) SetKeepAlivePeriod(d time.Duration) error {
	c.keepAlivePeriod = d
	return nil
}

func TestDialTargetIPv4FirstAndFallback(t *testing.T) {
	t.Run("ipv4 literal uses tcp4 only", func(t *testing.T) {
		var networks []string
		dial := func(_ context.Context, network, addr string) (net.Conn, error) {
			networks = append(networks, network)
			return nil, errors.New("refused")
		}
		_, err := dialTarget(context.Background(), dial, "100.64.0.10:12345")
		if err == nil {
			t.Fatal("expected error")
		}
		if len(networks) != 1 || networks[0] != "tcp4" {
			t.Fatalf("expected [tcp4], got %v", networks)
		}
	})

	t.Run("ipv6 literal uses tcp6 only", func(t *testing.T) {
		var networks []string
		dial := func(_ context.Context, network, addr string) (net.Conn, error) {
			networks = append(networks, network)
			return nil, errors.New("refused")
		}
		_, err := dialTarget(context.Background(), dial, "[fd7a:115c:a1e0::1]:12345")
		if err == nil {
			t.Fatal("expected error")
		}
		if len(networks) != 1 || networks[0] != "tcp6" {
			t.Fatalf("expected [tcp6], got %v", networks)
		}
	})

	t.Run("hostname prefers tcp4 when available", func(t *testing.T) {
		c1, c2 := net.Pipe()
		defer c1.Close()
		defer c2.Close()
		var networks []string
		dial := func(_ context.Context, network, addr string) (net.Conn, error) {
			networks = append(networks, network)
			return c1, nil
		}
		conn, err := dialTarget(context.Background(), dial, "mac.tailnet.ts.net:12345")
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if conn != c1 {
			t.Fatal("unexpected conn returned")
		}
		if len(networks) != 1 || networks[0] != "tcp4" {
			t.Fatalf("expected [tcp4], got %v", networks)
		}
	})

	t.Run("hostname falls back to tcp when tcp4 fails", func(t *testing.T) {
		c1, c2 := net.Pipe()
		defer c1.Close()
		defer c2.Close()
		var networks []string
		dial := func(_ context.Context, network, addr string) (net.Conn, error) {
			networks = append(networks, network)
			if network == "tcp4" {
				return nil, errors.New("no ipv4 route")
			}
			return c1, nil
		}
		conn, err := dialTarget(context.Background(), dial, "mac.tailnet.ts.net:12345")
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if conn != c1 {
			t.Fatal("unexpected conn returned")
		}
		if len(networks) != 2 || networks[0] != "tcp4" || networks[1] != "tcp" {
			t.Fatalf("expected [tcp4 tcp], got %v", networks)
		}
	})
}

func TestTuneTCPConn(t *testing.T) {
	c1, c2 := net.Pipe()
	defer c1.Close()
	defer c2.Close()

	tc := &tunableConn{Conn: c1}
	tuneTCPConn(tc)
	if !tc.noDelay || !tc.keepAlive || tc.keepAlivePeriod != 30*time.Second {
		t.Fatalf("unexpected tuning: noDelay=%v keepAlive=%v period=%v", tc.noDelay, tc.keepAlive, tc.keepAlivePeriod)
	}
	// Plain net.Pipe does not implement TCP tuning methods; must not panic.
	tuneTCPConn(c2)
}

func TestTunnelDialFailureLogsAndPipesCleanly(t *testing.T) {
	tm := newTunnelManager()
	defer func() {
		close(tm.stopCh)
		tm.closeAll()
	}()

	var mu sync.Mutex
	var logs []string
	tm.onDiag = func(msg string) {
		mu.Lock()
		logs = append(logs, msg)
		mu.Unlock()
	}

	entry, err := tm.open("100.64.0.99:9999", func(_ context.Context, network, addr string) (net.Conn, error) {
		return nil, errors.New("connection refused")
	})
	if err != nil {
		t.Fatalf("open failed: %v", err)
	}
	defer tm.closeTunnel(entry.id)

	// Two rapid connects should log once (rate-limited) and clean up activeConns.
	for range 2 {
		conn, err := net.DialTimeout("tcp", entry.localAddr, 2*time.Second)
		if err != nil {
			t.Fatalf("local dial failed: %v", err)
		}
		_, _ = io.ReadAll(conn)
		_ = conn.Close()
	}

	deadline := time.Now().Add(2 * time.Second)
	for time.Now().Before(deadline) {
		mu.Lock()
		n := len(logs)
		mu.Unlock()
		if n > 0 && entry.activeConns.Load() == 0 {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}

	mu.Lock()
	defer mu.Unlock()
	if len(logs) != 1 {
		t.Fatalf("expected 1 rate-limited diag log, got %d: %v", len(logs), logs)
	}
	if !strings.Contains(logs[0], "100.64.0.99:9999") || !strings.Contains(logs[0], "connection refused") {
		t.Fatalf("unexpected diag log: %q", logs[0])
	}
	if got := entry.activeConns.Load(); got != 0 {
		t.Fatalf("expected 0 activeConns after failure, got %d", got)
	}
}

func TestShouldRebindOnForeground(t *testing.T) {
	b := &tsnetBridge{
		state:         "running",
		networkOnline: true,
	}
	if b.shouldRebindOnForeground() {
		t.Fatal("healthy running state should not rebind on foreground resume")
	}

	b.recordNetworkUpdate(true, "wifi")
	if b.shouldRebindOnForeground() {
		t.Fatal("unchanged online wifi should not rebind on foreground resume")
	}

	b.recordNetworkUpdate(false, "")
	if !b.shouldRebindOnForeground() {
		t.Fatal("resuming after offline should rebind")
	}
	if b.shouldRebindOnForeground() {
		t.Fatal("subsequent foreground resume once online should not rebind again")
	}

	b.state = "starting"
	if !b.shouldRebindOnForeground() {
		t.Fatal("non-running state should allow rebind on foreground resume")
	}
}

func TestTunnelCapsAndLogRedaction(t *testing.T) {
	tm := newTunnelManager()
	tm.maxTunnels = 2
	tm.maxConnsPerTunnel = 1
	defer func() {
		close(tm.stopCh)
		tm.closeAll()
	}()

	holdStarted := make(chan struct{}, 4)
	release := make(chan struct{})
	dial := func(_ context.Context, _, _ string) (net.Conn, error) {
		c1, c2 := net.Pipe()
		go func() {
			holdStarted <- struct{}{}
			<-release
			_ = c2.Close()
		}()
		return c1, nil
	}

	t1, err := tm.open("100.64.0.1:1000", dial)
	if err != nil {
		t.Fatalf("first tunnel open failed: %v", err)
	}
	t2, err := tm.open("100.64.0.2:1000", dial)
	if err != nil {
		t.Fatalf("second tunnel open failed: %v", err)
	}
	// Mark both active by holding a conn so pruneIdle cannot reclaim them.
	c1, err := net.DialTimeout("tcp", t1.localAddr, time.Second)
	if err != nil {
		t.Fatalf("dial t1 failed: %v", err)
	}
	defer c1.Close()
	c2, err := net.DialTimeout("tcp", t2.localAddr, time.Second)
	if err != nil {
		t.Fatalf("dial t2 failed: %v", err)
	}
	defer c2.Close()
	<-holdStarted
	<-holdStarted

	if _, err := tm.open("100.64.0.3:1000", dial); err == nil {
		t.Fatal("expected error when maxTunnels limit is reached")
	}

	// Second concurrent connection on t1 must be dropped because maxConnsPerTunnel == 1.
	extra, err := net.DialTimeout("tcp", t1.localAddr, time.Second)
	if err == nil {
		_ = extra.SetReadDeadline(time.Now().Add(500 * time.Millisecond))
		buf := make([]byte, 1)
		n, readErr := extra.Read(buf)
		_ = extra.Close()
		if n != 0 || readErr == nil {
			t.Fatalf("expected rejected extra connection, got n=%d err=%v", n, readErr)
		}
	}
	close(release)

	if got := sanitizeProxyForLog("http://alice:s3cr3t@proxy.internal:8080"); got != "http://proxy.internal:8080" {
		t.Fatalf("unexpected sanitized proxy: %q", got)
	}
	if got := sanitizeProxyForLog("not a url"); got != "<redacted-proxy>" {
		t.Fatalf("unexpected invalid proxy sanitization: %q", got)
	}
	redacted := redactDiagLog("authkey=tskey-auth-secret123 Bearer abc.def.ghi https://u:p@host.example?token=xyz")
	if strings.Contains(redacted, "secret123") || strings.Contains(redacted, "abc.def.ghi") || strings.Contains(redacted, "u:p@") || strings.Contains(redacted, "=xyz") {
		t.Fatalf("diag log was not fully redacted: %q", redacted)
	}
}
