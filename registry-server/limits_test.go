package main

import (
	"net"
	"sync/atomic"
	"testing"
	"time"
)

type addrConn struct {
	net.Conn
	remote net.Addr
}

func (c addrConn) RemoteAddr() net.Addr { return c.remote }

func connFrom(t *testing.T, ip string) (net.Conn, net.Conn) {
	t.Helper()

	server, client := net.Pipe()
	t.Cleanup(func() {
		server.Close()
		client.Close()
	})
	remote := &net.TCPAddr{IP: net.ParseIP(ip), Port: 40000}
	return addrConn{Conn: server, remote: remote}, client
}

func eventually(t *testing.T, what string, cond func() bool) {
	t.Helper()

	deadline := time.Now().Add(testTimeout)
	for !cond() {
		if time.Now().After(deadline) {
			t.Fatalf("timed out waiting until %s", what)
		}
		time.Sleep(5 * time.Millisecond)
	}
}

func isClosed(t *testing.T, client net.Conn) bool {
	t.Helper()

	if err := client.SetReadDeadline(time.Now().Add(testTimeout)); err != nil {
		return true
	}
	_, err := client.Read(make([]byte, 1))
	return err != nil
}

func TestSourceLimiterBoundsEachSource(t *testing.T) {
	l := newSourceLimiter(2)

	if !l.acquire("10.0.0.1") || !l.acquire("10.0.0.1") {
		t.Fatal("a source under the bound was refused")
	}
	if l.acquire("10.0.0.1") {
		t.Fatal("a source over the bound was accepted")
	}
	if !l.acquire("10.0.0.2") {
		t.Fatal("another source was refused because of the first one")
	}

	l.release("10.0.0.1")
	if !l.acquire("10.0.0.1") {
		t.Fatal("a released slot was not reusable")
	}
}

func TestSourceLimiterLeavesNoEmptyEntry(t *testing.T) {
	l := newSourceLimiter(2)

	l.acquire("10.0.0.1")
	l.release("10.0.0.1")

	if _, ok := l.live["10.0.0.1"]; ok {
		t.Fatal("a source with no live connection is still tracked")
	}
}

func TestSourceOfDropsThePort(t *testing.T) {
	cases := []struct {
		addr net.Addr
		want string
	}{
		{&net.TCPAddr{IP: net.ParseIP("10.0.0.1"), Port: 1234}, "10.0.0.1"},
		{&net.TCPAddr{IP: net.ParseIP("10.0.0.1"), Port: 5678}, "10.0.0.1"},
		{&net.TCPAddr{IP: net.ParseIP("2001:db8::1"), Port: 1234}, "2001:db8::1"},
	}
	for _, c := range cases {
		if got := sourceOf(c.addr); got != c.want {
			t.Fatalf("sourceOf(%v) = %q, want %q", c.addr, got, c.want)
		}
	}
}

func TestOneSourceOverTheBoundIsRefusedAtAccept(t *testing.T) {
	sources := newSourceLimiter(maxConnsPerSource)
	slots := make(chan struct{}, maxConns)
	release := make(chan struct{})
	defer close(release)

	var handled atomic.Int32
	hold := func(net.Conn) {
		handled.Add(1)
		<-release
	}

	for i := 0; i < maxConnsPerSource; i++ {
		server, _ := connFrom(t, "10.0.0.1")
		if !admit(server, sources, slots, hold) {
			t.Fatalf("connection %d under the bound was refused", i+1)
		}
	}

	server, client := connFrom(t, "10.0.0.1")
	if admit(server, sources, slots, hold) {
		t.Fatal("the connection over the per source bound was accepted")
	}
	if !isClosed(t, client) {
		t.Fatal("the refused connection was left open")
	}

	other, _ := connFrom(t, "10.0.0.2")
	if !admit(other, sources, slots, hold) {
		t.Fatal("a connection from a second address was refused")
	}

	eventually(t, "every admitted connection reaches its handler", func() bool {
		return handled.Load() == int32(maxConnsPerSource+1)
	})
}

func TestTheServerWideBoundStillApplies(t *testing.T) {
	sources := newSourceLimiter(maxConnsPerSource)
	slots := make(chan struct{}, 1)
	release := make(chan struct{})
	defer close(release)

	hold := func(net.Conn) { <-release }

	first, _ := connFrom(t, "10.0.0.1")
	if !admit(first, sources, slots, hold) {
		t.Fatal("the first connection was refused")
	}

	second, client := connFrom(t, "10.0.0.2")
	if admit(second, sources, slots, hold) {
		t.Fatal("a connection past the server wide bound was accepted")
	}
	if !isClosed(t, client) {
		t.Fatal("the refused connection was left open")
	}
	if got := sources.count("10.0.0.2"); got != 0 {
		t.Fatalf("the refused source still counts %d live connections", got)
	}
}

func TestTheCountersAreReleasedOnEveryExitPath(t *testing.T) {
	cases := map[string]func(net.Conn){
		"normal return": func(net.Conn) {},
		"panic":         func(net.Conn) { panic("handler failure") },
	}

	for name, handle := range cases {
		t.Run(name, func(t *testing.T) {
			sources := newSourceLimiter(maxConnsPerSource)
			slots := make(chan struct{}, maxConns)

			server, _ := connFrom(t, "10.0.0.1")
			if !admit(server, sources, slots, handle) {
				t.Fatal("the connection was refused")
			}

			eventually(t, "the counters are released", func() bool {
				return sources.count("10.0.0.1") == 0 && len(slots) == 0
			})
		})
	}
}

func TestTheCountersAreReleasedWhenTheHandshakeFails(t *testing.T) {
	sources := newSourceLimiter(maxConnsPerSource)
	slots := make(chan struct{}, maxConns)
	reg := NewRegistry()

	server, client := connFrom(t, "10.0.0.1")
	if !admit(server, sources, slots, func(c net.Conn) {
		handleConnection(c, reg, 1, idleTimeout)
	}) {
		t.Fatal("the connection was refused")
	}

	if err := client.SetDeadline(time.Now().Add(testTimeout)); err != nil {
		t.Fatalf("unable to set a deadline: %v", err)
	}
	go client.Write([]byte("HELLO not-a-key not-a-key\n"))
	buf := make([]byte, 256)
	if _, err := client.Read(buf); err != nil {
		t.Fatalf("no reply to a bad HELLO: %v", err)
	}
	client.Close()

	eventually(t, "the counters are released", func() bool {
		return sources.count("10.0.0.1") == 0 && len(slots) == 0
	})
}
