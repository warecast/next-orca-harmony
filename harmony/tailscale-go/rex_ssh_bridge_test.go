package main

import (
	"context"
	"encoding/hex"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
)

func TestSanitizeRexSocketPath(t *testing.T) {
	if got, err := sanitizeRexSocketPath(""); err != nil || got != "" {
		t.Fatalf("expected empty ok, got %q %v", got, err)
	}
	if got, err := sanitizeRexSocketPath("  /run/user/1000/rex/server.sock  "); err != nil || got != "/run/user/1000/rex/server.sock" {
		t.Fatalf("unexpected sanitize result: %q %v", got, err)
	}
	for _, bad := range []string{"relative.sock", "/bad\npath", "/bad\x00path"} {
		if _, err := sanitizeRexSocketPath(bad); err == nil {
			t.Fatalf("expected error for %q", bad)
		}
	}
}

func TestRexProxyHandlerAuthAndWebSocketRelay(t *testing.T) {
	// Mock upstream Rex Unix-socket HTTP/WS server.
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen mock upstream: %v", err)
	}
	defer func() { _ = ln.Close() }()

	mux := http.NewServeMux()
	mux.HandleFunc("/api/control", func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "" || r.URL.Query().Get("token") != "" {
			http.Error(w, "token leaked upstream", http.StatusBadRequest)
			return
		}
		c, acceptErr := websocket.Accept(w, r, &websocket.AcceptOptions{
			Subprotocols:       []string{"rex.control.v1"},
			InsecureSkipVerify: true,
		})
		if acceptErr != nil {
			return
		}
		defer func() { _ = c.Close(websocket.StatusNormalClosure, "") }()
		typ, data, readErr := c.Read(r.Context())
		if readErr != nil {
			return
		}
		_ = c.Write(r.Context(), typ, append([]byte("echo:"), data...))
	})
	mux.HandleFunc("/api/data", func(w http.ResponseWriter, r *http.Request) {
		c, acceptErr := websocket.Accept(w, r, &websocket.AcceptOptions{
			Subprotocols:       []string{"rex.data.terminal.v1"},
			InsecureSkipVerify: true,
		})
		if acceptErr != nil {
			return
		}
		defer func() { _ = c.Close(websocket.StatusNormalClosure, "") }()
		typ, data, readErr := c.Read(r.Context())
		if readErr != nil {
			return
		}
		_ = c.Write(r.Context(), typ, data)
	})
	srv := &http.Server{Handler: mux}
	go func() { _ = srv.Serve(ln) }()
	defer func() { _ = srv.Close() }()

	token := []byte(hex.EncodeToString([]byte("0123456789abcdef0123456789abcdef")))
	proxy := httptest.NewServer(newRexProxyHandler(
		"/mock/rex.sock",
		token,
		func(_ string) (net.Conn, error) {
			return net.Dial("tcp", ln.Addr().String())
		},
		func() bool { return true },
	))
	defer proxy.Close()

	// 1. Unauthorized without token.
	resp, err := http.Get(proxy.URL + "/api/control")
	if err != nil {
		t.Fatalf("get unauth: %v", err)
	}
	_ = resp.Body.Close()
	if resp.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401, got %d", resp.StatusCode)
	}

	// 2. Unknown path rejected even with valid token.
	req, _ := http.NewRequest(http.MethodGet, proxy.URL+"/api/other", nil)
	req.Header.Set("Authorization", "Bearer "+string(token))
	resp2, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("get other: %v", err)
	}
	_ = resp2.Body.Close()
	if resp2.StatusCode != http.StatusNotFound {
		t.Fatalf("expected 404, got %d", resp2.StatusCode)
	}

	// 3. Control WS text frame echo via ?token= with subprotocol preserved & token stripped.
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	ctrlURL := "ws" + strings.TrimPrefix(proxy.URL, "http") + "/api/control?token=" + string(token)
	c1, _, err := websocket.Dial(ctx, ctrlURL, &websocket.DialOptions{Subprotocols: []string{"rex.control.v1"}})
	if err != nil {
		t.Fatalf("dial control ws: %v", err)
	}
	defer func() { _ = c1.CloseNow() }()
	if err := c1.Write(ctx, websocket.MessageText, []byte(`{"type":"hello"}`)); err != nil {
		t.Fatalf("write ctrl: %v", err)
	}
	_, msg, err := c1.Read(ctx)
	if err != nil || string(msg) != `echo:{"type":"hello"}` {
		t.Fatalf("unexpected ctrl reply: %q %v", string(msg), err)
	}

	// 4. Data WS binary frame echo via Bearer header.
	dataURL := "ws" + strings.TrimPrefix(proxy.URL, "http") + "/api/data"
	c2, _, err := websocket.Dial(ctx, dataURL, &websocket.DialOptions{
		Subprotocols: []string{"rex.data.terminal.v1"},
		HTTPHeader:   http.Header{"Authorization": []string{"Bearer " + string(token)}},
	})
	if err != nil {
		t.Fatalf("dial data ws: %v", err)
	}
	defer func() { _ = c2.CloseNow() }()
	hello := []byte{0x01, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16}
	if err := c2.Write(ctx, websocket.MessageBinary, hello); err != nil {
		t.Fatalf("write data: %v", err)
	}
	typ, got, err := c2.Read(ctx)
	if err != nil || typ != websocket.MessageBinary || string(got) != string(hello) {
		t.Fatalf("unexpected data reply: typ=%v len=%d err=%v", typ, len(got), err)
	}
}
