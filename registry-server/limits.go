package main

import (
	"errors"
	"fmt"
	"net"
	"os"
	"sync"
	"time"
)

const ipv6SourcePrefix = 64

type sourceLimiter struct {
	mu   sync.Mutex
	max  int
	live map[string]int
}

func newSourceLimiter(max int) *sourceLimiter {
	return &sourceLimiter{max: max, live: make(map[string]int)}
}

func (l *sourceLimiter) acquire(source string) bool {
	l.mu.Lock()
	defer l.mu.Unlock()

	if l.live[source] >= l.max {
		return false
	}
	l.live[source]++
	return true
}

func (l *sourceLimiter) release(source string) {
	l.mu.Lock()
	defer l.mu.Unlock()

	if l.live[source] <= 1 {
		delete(l.live, source)
		return
	}
	l.live[source]--
}

func (l *sourceLimiter) count(source string) int {
	l.mu.Lock()
	defer l.mu.Unlock()

	return l.live[source]
}

func sourceOf(addr net.Addr) string {
	host, _, err := net.SplitHostPort(addr.String())
	if err != nil {
		return addr.String()
	}

	ip := net.ParseIP(host)
	if ip == nil {
		return host
	}
	if v4 := ip.To4(); v4 != nil {
		return v4.String()
	}
	prefix := ip.Mask(net.CIDRMask(ipv6SourcePrefix, 8*net.IPv6len))
	return fmt.Sprintf("%s/%d", prefix, ipv6SourcePrefix)
}

func serve(ln net.Listener, backoff time.Duration, accept func(net.Conn)) error {
	for {
		conn, err := ln.Accept()
		if err != nil {
			if errors.Is(err, net.ErrClosed) {
				return err
			}
			fmt.Fprintf(os.Stderr, "server: unable to accept: %v\n", err)
			time.Sleep(backoff)
			continue
		}
		accept(conn)
	}
}

func admit(conn net.Conn, sources *sourceLimiter, slots chan struct{}, handle func(net.Conn)) bool {
	source := sourceOf(conn.RemoteAddr())
	if !sources.acquire(source) {
		conn.Close()
		return false
	}

	select {
	case slots <- struct{}{}:
	default:
		sources.release(source)
		conn.Close()
		return false
	}

	go func() {
		defer func() { <-slots }()
		defer sources.release(source)
		defer func() {
			if recover() != nil {
				conn.Close()
				fmt.Fprintln(os.Stderr, "server: a connection handler panicked")
			}
		}()
		handle(conn)
	}()
	return true
}
