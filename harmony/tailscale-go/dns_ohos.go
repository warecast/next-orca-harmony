package main

import (
	"context"
	"net"
	"strings"
	"sync"
	"time"

	"tailscale.com/net/dnscache"
)

var (
	fallbackDNSServers = []string{
		"223.5.5.5:53",
		"1.1.1.1:53",
		"8.8.8.8:53",
	}

	ohosDNSMu      sync.RWMutex
	ohosDNSServers []string
)

// installOHOSResolver installs a pure-Go DNS resolver fallback so Tailscale
// control/DERP lookups still succeed inside HarmonyOS sandboxes without /etc/resolv.conf.
func installOHOSResolver() {
	ohosDial := func(ctx context.Context, network, address string) (net.Conn, error) {
		dialer := &net.Dialer{Timeout: 4 * time.Second}
		candidates := snapshotDNSServers()
		if address != "" && !isLoopbackDNS(address) {
			candidates = append([]string{address}, candidates...)
		}

		var lastErr error
		for _, server := range candidates {
			conn, err := dialer.DialContext(ctx, network, server)
			if err == nil {
				return conn, nil
			}
			lastErr = err
		}
		if lastErr != nil {
			return nil, lastErr
		}
		return dialer.DialContext(ctx, network, fallbackDNSServers[0])
	}

	fwd := dnscache.Get().Forward
	if fwd == nil {
		fwd = &net.Resolver{}
		dnscache.Get().Forward = fwd
	}
	fwd.PreferGo = true
	fwd.Dial = ohosDial
	net.DefaultResolver = fwd
}

func setOHOSDNSServers(servers []string) {
	cleaned := make([]string, 0, len(servers))
	seen := make(map[string]struct{}, len(servers))
	for _, raw := range servers {
		normalized := normalizeDNSAddr(raw)
		if normalized == "" {
			continue
		}
		if _, dup := seen[normalized]; dup {
			continue
		}
		seen[normalized] = struct{}{}
		cleaned = append(cleaned, normalized)
	}

	ohosDNSMu.Lock()
	ohosDNSServers = cleaned
	ohosDNSMu.Unlock()
}

func snapshotDNSServers() []string {
	ohosDNSMu.RLock()
	custom := make([]string, len(ohosDNSServers))
	copy(custom, ohosDNSServers)
	ohosDNSMu.RUnlock()

	result := make([]string, 0, len(custom)+len(fallbackDNSServers))
	seen := make(map[string]struct{}, len(custom)+len(fallbackDNSServers))
	for _, s := range custom {
		if _, ok := seen[s]; !ok {
			seen[s] = struct{}{}
			result = append(result, s)
		}
	}
	for _, s := range fallbackDNSServers {
		if _, ok := seen[s]; !ok {
			seen[s] = struct{}{}
			result = append(result, s)
		}
	}
	return result
}

func normalizeDNSAddr(raw string) string {
	s := strings.TrimSpace(raw)
	if s == "" {
		return ""
	}
	if host, port, err := net.SplitHostPort(s); err == nil {
		ip := net.ParseIP(host)
		if ip == nil || ip.IsLoopback() || port == "" {
			return ""
		}
		return net.JoinHostPort(ip.String(), port)
	}
	ip := net.ParseIP(s)
	if ip == nil || ip.IsLoopback() {
		return ""
	}
	return net.JoinHostPort(ip.String(), "53")
}

func isLoopbackDNS(addr string) bool {
	host, _, err := net.SplitHostPort(addr)
	if err != nil {
		host = addr
	}
	ip := net.ParseIP(host)
	return ip != nil && ip.IsLoopback()
}
