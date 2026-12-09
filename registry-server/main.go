package main

import (
	"bufio"
	"context"
	"crypto/tls"
	"encoding/base64"
	"fmt"
	"net"
	"os"
	"strings"
	"sync/atomic"
	"time"
)

const (
	defaultAddr = ":8080"
	defaultCert = "server.crt"
	defaultKey  = "server.key"

	keepAlivePeriod = 30 * time.Second

	authTimeout  = 10 * time.Second
	writeTimeout = 10 * time.Second
	idleTimeout  = 30 * time.Minute

	maxConns          = 1024
	maxConnsPerSource = 16

	acceptBackoff = 100 * time.Millisecond

	maxHandshakes = 10

	maxLineLen = 2048

	maxBlobLen = 1024
)

func env(name, fallback string) string {
	if v := os.Getenv(name); v != "" {
		return v
	}
	return fallback
}

func main() {
	addr := env("REGISTRY_ADDR", defaultAddr)
	certPath := env("REGISTRY_TLS_CERT", defaultCert)
	keyPath := env("REGISTRY_TLS_KEY", defaultKey)

	cert, err := tls.LoadX509KeyPair(certPath, keyPath)
	if err != nil {
		fmt.Fprintf(os.Stderr, "server: unable to load certificate %s and key %s: %v\n", certPath, keyPath, err)
		os.Exit(1)
	}

	lc := net.ListenConfig{KeepAlive: keepAlivePeriod}
	base, err := lc.Listen(context.Background(), "tcp", addr)
	if err != nil {
		fmt.Fprintf(os.Stderr, "server: unable to listen on %s: %v\n", addr, err)
		os.Exit(1)
	}

	ln := tls.NewListener(base, &tls.Config{
		Certificates: []tls.Certificate{cert},
		MinVersion:   tls.VersionTLS13,
	})

	reg := NewRegistry()

	fmt.Printf("server: listening on %s\n", addr)

	slots := make(chan struct{}, maxConns)
	sources := newSourceLimiter(maxConnsPerSource)

	var nextConn atomic.Uint64

	err = serve(ln, acceptBackoff, func(conn net.Conn) {
		connID := nextConn.Add(1)
		admit(conn, sources, slots, func(c net.Conn) {
			handleConnection(c, reg, connID, authTimeout, idleTimeout)
		})
	})
	fmt.Fprintf(os.Stderr, "server: stopped accepting: %v\n", err)
	os.Exit(1)
}

func handleConnection(conn net.Conn, reg *Registry, connID uint64, auth, idle time.Duration) {
	defer conn.Close()

	if err := conn.SetDeadline(time.Now().Add(auth)); err != nil {
		return
	}

	var h handshake
	defer func() {
		if h.id != "" {
			reg.RemoveConn(h.id, connID)
		}
	}()

	w := bufio.NewWriter(conn)
	reply := func(format string, args ...any) error {
		if err := conn.SetWriteDeadline(time.Now().Add(writeTimeout)); err != nil {
			return err
		}
		fmt.Fprintf(w, format+"\n", args...)
		return w.Flush()
	}

	handshakes := 0

	sc := bufio.NewScanner(conn)
	sc.Buffer(make([]byte, 0, 256), maxLineLen)

	for sc.Scan() {
		fields := strings.Fields(sc.Text())
		if len(fields) == 0 {
			continue
		}

		cmd := strings.ToUpper(fields[0])
		if !h.authed && cmd != "HELLO" && cmd != "AUTH" && cmd != "QUIT" {
			if err := reply("ERR unauthenticated"); err != nil {
				return
			}
			continue
		}

		var err error
		switch cmd {
		case "HELLO":
			handshakes++
			if handshakes > maxHandshakes {
				// Last word before closing: the connection is dropped either way.
				_ = reply("ERR too-many-handshakes")
				return
			}
			err = h.hello(reply, fields)
		case "AUTH":
			err = h.auth(reply, fields)
		case "PUBLISH":
			err = doPublish(reg, reply, fields, h.id, connID)
		case "FETCH":
			err = doFetch(reg, reply, fields, h.id)
		case "QUIT":
			// Last word before closing: the connection is dropped either way.
			_ = reply("BYE")
			return
		default:
			err = reply("ERR unknown-command")
		}
		if err != nil {
			return
		}

		if h.authed {
			if err := conn.SetReadDeadline(time.Now().Add(idle)); err != nil {
				return
			}
		}
	}
}

type replyFunc func(format string, args ...any) error

func doPublish(reg *Registry, reply replyFunc, fields []string, owner string, connID uint64) error {
	if len(fields) != 3 {
		return reply("ERR usage PUBLISH <recipient-id> <blob-b64>")
	}

	recipient := strings.ToLower(fields[1])
	if !ValidID(recipient) {
		return reply("ERR bad-id")
	}

	blob := fields[2]
	if len(blob) > maxBlobLen {
		return reply("ERR blob-too-large")
	}
	if _, err := base64.StdEncoding.DecodeString(blob); err != nil {
		return reply("ERR bad-blob")
	}

	if err := reg.Publish(owner, connID, recipient, blob); err != nil {
		return reply("ERR %s", err)
	}
	return reply("OK")
}

func doFetch(reg *Registry, reply replyFunc, fields []string, requester string) error {
	if len(fields) != 2 {
		return reply("ERR usage FETCH <owner-id>")
	}

	owner := strings.ToLower(fields[1])
	if !ValidID(owner) {
		return reply("ERR bad-id")
	}

	blob, ok := reg.Fetch(owner, requester)
	if !ok {
		return reply("NOTFOUND %s", owner)
	}
	return reply("BLOB %s %s", owner, blob)
}
