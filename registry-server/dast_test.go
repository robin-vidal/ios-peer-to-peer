package main

import (
	"bufio"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

type dastServer struct {
	address string
	pin     string
	roots   *x509.CertPool
}

type dastClient struct {
	conn  *tls.Conn
	lines *bufio.Reader
}

func startDASTServer(t *testing.T) dastServer {
	t.Helper()

	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatalf("generate TLS key: %v", err)
	}

	now := time.Now()
	template := &x509.Certificate{
		SerialNumber:          big.NewInt(1),
		NotBefore:             now.Add(-time.Minute),
		NotAfter:              now.Add(time.Hour),
		KeyUsage:              x509.KeyUsageDigitalSignature | x509.KeyUsageCertSign,
		ExtKeyUsage:           []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		BasicConstraintsValid: true,
		IsCA:                  true,
		DNSNames:              []string{"localhost"},
	}
	der, err := x509.CreateCertificate(rand.Reader, template, template, &key.PublicKey, key)
	if err != nil {
		t.Fatalf("create self-signed TLS certificate: %v", err)
	}
	parsedCert, err := x509.ParseCertificate(der)
	if err != nil {
		t.Fatalf("parse generated TLS certificate: %v", err)
	}

	cert := tls.Certificate{
		Certificate: [][]byte{der},
		PrivateKey:  key,
		Leaf:        parsedCert,
	}
	listener, err := tls.Listen("tcp", "127.0.0.1:0", &tls.Config{
		Certificates: []tls.Certificate{cert},
		MinVersion:   tls.VersionTLS13,
	})
	if err != nil {
		t.Fatalf("listen on loopback with TLS: %v", err)
	}

	reg := NewRegistry()
	var nextConn atomic.Uint64
	var handlers sync.WaitGroup
	done := make(chan error, 1)
	go func() {
		done <- serve(listener, acceptBackoff, func(conn net.Conn) {
			connID := nextConn.Add(1)
			handlers.Add(1)
			go func() {
				defer handlers.Done()
				handleConnection(conn, reg, connID, authTimeout, idleTimeout)
			}()
		})
	}()

	roots := x509.NewCertPool()
	roots.AddCert(parsedCert)
	fingerprint := sha256.Sum256(der)

	t.Cleanup(func() {
		_ = listener.Close()
		if err := <-done; !errors.Is(err, net.ErrClosed) {
			t.Errorf("server stopped with %v, want closed listener", err)
		}
		handlers.Wait()
	})

	return dastServer{
		address: listener.Addr().String(),
		pin:     hex.EncodeToString(fingerprint[:]),
		roots:   roots,
	}
}

func (s dastServer) dial(pin string) (*dastClient, error) {
	raw, err := (&net.Dialer{Timeout: testTimeout}).Dial("tcp", s.address)
	if err != nil {
		return nil, err
	}

	pinnedFingerprint, err := hex.DecodeString(pin)
	if err != nil || len(pinnedFingerprint) != sha256.Size {
		_ = raw.Close()
		return nil, fmt.Errorf("invalid test certificate pin")
	}

	conn := tls.Client(raw, &tls.Config{
		MinVersion: tls.VersionTLS13,
		RootCAs:    s.roots,
		ServerName: "localhost",
		VerifyConnection: func(state tls.ConnectionState) error {
			if len(state.PeerCertificates) != 1 {
				return fmt.Errorf("expected one peer certificate")
			}
			actual := sha256.Sum256(state.PeerCertificates[0].Raw)
			if subtle.ConstantTimeCompare(actual[:], pinnedFingerprint) != 1 {
				return fmt.Errorf("certificate pin mismatch")
			}
			return nil
		},
	})
	if err := conn.SetDeadline(time.Now().Add(testTimeout)); err != nil {
		_ = raw.Close()
		return nil, err
	}
	if err := conn.Handshake(); err != nil {
		_ = raw.Close()
		return nil, err
	}
	if err := conn.SetDeadline(time.Time{}); err != nil {
		_ = raw.Close()
		return nil, err
	}

	return &dastClient{conn: conn, lines: bufio.NewReader(conn)}, nil
}

func (c *dastClient) close() {
	_ = c.conn.Close()
}

func (c *dastClient) send(t *testing.T, request string) string {
	t.Helper()

	if err := c.conn.SetDeadline(time.Now().Add(testTimeout)); err != nil {
		t.Fatalf("set request deadline: %v", err)
	}
	if _, err := io.WriteString(c.conn, request+"\n"); err != nil {
		t.Fatalf("send %q: %v", request, err)
	}
	reply, err := c.lines.ReadString('\n')
	if err != nil {
		t.Fatalf("read reply to %q: %v", request, err)
	}
	return strings.TrimSuffix(reply, "\n")
}

func (c *dastClient) hello(t *testing.T, identity testIdentity) []byte {
	t.Helper()

	signPub, boxPub := identity.encoded()
	reply := strings.Fields(c.send(t, "HELLO "+signPub+" "+boxPub))
	if len(reply) != 2 || reply[0] != "CHALLENGE" {
		t.Fatalf("HELLO returned %q, want CHALLENGE <nonce-b64>", strings.Join(reply, " "))
	}
	nonce, err := base64.StdEncoding.DecodeString(reply[1])
	if err != nil {
		t.Fatalf("decode challenge: %v", err)
	}
	return nonce
}

func (c *dastClient) authenticate(t *testing.T, identity testIdentity) string {
	t.Helper()

	nonce := c.hello(t, identity)
	reply := c.send(t, "AUTH "+identity.sign(t, nonce))
	want := "OK " + identity.parse(t).ID()
	if reply != want {
		t.Fatalf("AUTH returned %q, want %q", reply, want)
	}
	return strings.TrimPrefix(reply, "OK ")
}

func dastSign(t *testing.T, identity testIdentity, domain string, nonce []byte) string {
	t.Helper()

	message := append([]byte(domain), nonce...)
	digest := sha256.Sum256(message)
	r, s, err := ecdsa.Sign(rand.Reader, identity.signKey, digest[:])
	if err != nil {
		t.Fatalf("sign challenge: %v", err)
	}
	signature := make([]byte, signatureLen)
	half := signatureLen / 2
	r.FillBytes(signature[:half])
	s.FillBytes(signature[half:])
	return base64.StdEncoding.EncodeToString(signature)
}

func TestDASTTLSCertificatePin(t *testing.T) {
	server := startDASTServer(t)

	client, err := server.dial(server.pin)
	if err != nil {
		t.Fatalf("the matching certificate pin was refused: %v", err)
	}
	client.hello(t, newTestIdentity(t))
	client.close()

	wrongPin := strings.Repeat("0", sha256.Size*2)
	if wrongPin == server.pin {
		wrongPin = strings.Repeat("1", sha256.Size*2)
	}
	if _, err := server.dial(wrongPin); err == nil {
		t.Fatal("the mismatched certificate pin was accepted")
	}
}

func TestDASTHandshakeReplaysAndKeyBinding(t *testing.T) {
	server := startDASTServer(t)
	identity := newTestIdentity(t)

	first, err := server.dial(server.pin)
	if err != nil {
		t.Fatalf("connect: %v", err)
	}
	defer first.close()

	nonce := first.hello(t, identity)
	signature := identity.sign(t, nonce)
	if got := first.send(t, "AUTH "+signature); got != "OK "+identity.parse(t).ID() {
		t.Fatalf("AUTH returned %q", got)
	}

	replay, err := server.dial(server.pin)
	if err != nil {
		t.Fatalf("connect for replay: %v", err)
	}
	defer replay.close()
	if got := replay.send(t, "AUTH "+signature); got != "ERR no-challenge" {
		t.Fatalf("replayed AUTH returned %q, want ERR no-challenge", got)
	}

	wrongDomain, err := server.dial(server.pin)
	if err != nil {
		t.Fatalf("connect for wrong-domain signature: %v", err)
	}
	defer wrongDomain.close()
	nonce = wrongDomain.hello(t, identity)
	wrongSignature := dastSign(t, identity, "not-ios-registry-auth-v1", nonce)
	if got := wrongDomain.send(t, "AUTH "+wrongSignature); got != "ERR bad-signature" {
		t.Fatalf("wrong-domain AUTH returned %q, want ERR bad-signature", got)
	}

	mismatchedKey, err := server.dial(server.pin)
	if err != nil {
		t.Fatalf("connect for mismatched signing key: %v", err)
	}
	defer mismatchedKey.close()
	nonce = mismatchedKey.hello(t, identity)
	otherIdentity := newTestIdentity(t)
	if got := mismatchedKey.send(t, "AUTH "+otherIdentity.sign(t, nonce)); got != "ERR bad-signature" {
		t.Fatalf("AUTH signed by a key outside HELLO returned %q, want ERR bad-signature", got)
	}
}

func TestDASTExpiredChallengeIsMaskedByTheConnectionDeadline(t *testing.T) {
	server := startDASTServer(t)
	client, err := server.dial(server.pin)
	if err != nil {
		t.Fatalf("connect: %v", err)
	}
	defer client.close()

	identity := newTestIdentity(t)
	client.hello(t, identity)

	started := time.Now()
	if err := client.conn.SetReadDeadline(time.Now().Add(authTimeout + 2*time.Second)); err != nil {
		t.Fatalf("set deadline while waiting for server close: %v", err)
	}
	reply, err := client.lines.ReadString('\n')
	if err == nil {
		t.Fatalf("the server replied %q after the pre-auth deadline", strings.TrimSuffix(reply, "\n"))
	}
	var netErr net.Error
	if errors.As(err, &netErr) && netErr.Timeout() {
		t.Fatalf("the server did not close at its pre-auth deadline: %v", err)
	}
	if elapsed := time.Since(started); elapsed < authTimeout-time.Second {
		t.Fatalf("the server closed after %v, before the pre-auth deadline", elapsed)
	}
}

func TestDASTPublishFetchAndRecipientLimits(t *testing.T) {
	server := startDASTServer(t)
	ownerIdentity := newTestIdentity(t)
	owner, err := server.dial(server.pin)
	if err != nil {
		t.Fatalf("connect owner: %v", err)
	}
	defer owner.close()
	ownerID := owner.authenticate(t, ownerIdentity)

	thirdParty := testID(90000)
	if got := owner.send(t, "PUBLISH "+thirdParty+" YmxvYg=="); got != "OK" {
		t.Fatalf("PUBLISH for recipient with no live connection returned %q, want OK", got)
	}

	oversizedBlob := strings.Repeat("A", maxBlobLen+1)
	if got := owner.send(t, "PUBLISH "+testID(90001)+" "+oversizedBlob); got != "ERR blob-too-large" {
		t.Fatalf("oversized PUBLISH returned %q, want ERR blob-too-large", got)
	}

	for i := 0; i < maxRecipientsPerOwner-1; i++ {
		request := fmt.Sprintf("PUBLISH %s YQ==", testID(1000+i))
		if got := owner.send(t, request); got != "OK" {
			t.Fatalf("PUBLISH for recipient %d returned %q, want OK", i+2, got)
		}
	}
	if got := owner.send(t, "PUBLISH "+thirdParty+" bmV3"); got != "OK" {
		t.Fatalf("replacing a recipient at the cap returned %q, want OK", got)
	}
	if got := owner.send(t, "PUBLISH "+testID(90002)+" YQ=="); got != "ERR too-many-recipients" {
		t.Fatalf("65th recipient returned %q, want ERR too-many-recipients", got)
	}

	requester, err := server.dial(server.pin)
	if err != nil {
		t.Fatalf("connect requester: %v", err)
	}
	defer requester.close()
	requester.authenticate(t, newTestIdentity(t))
	if got := requester.send(t, "FETCH "+ownerID); got != "NOTFOUND "+ownerID {
		t.Fatalf("FETCH for a blob addressed to a third party returned %q, want NOTFOUND %s", got, ownerID)
	}
}

func TestDASTSlowReaderIsClosedWithoutAnErrorReply(t *testing.T) {
	serverConn, clientConn := net.Pipe()
	done := make(chan struct{})
	go func() {
		handleConnection(serverConn, NewRegistry(), 1, authTimeout, idleTimeout)
		close(done)
	}()
	defer clientConn.Close()

	if err := clientConn.SetWriteDeadline(time.Now().Add(writeTimeout + 2*time.Second)); err != nil {
		t.Fatalf("set request deadline: %v", err)
	}
	started := time.Now()
	if _, err := io.WriteString(clientConn, "SOMETHING\n"); err != nil {
		t.Fatalf("send request to blocked-reader simulation: %v", err)
	}

	select {
	case <-done:
	case <-time.After(writeTimeout + 2*time.Second):
		t.Fatal("the server did not close a connection whose reply could not be written")
	}
	if elapsed := time.Since(started); elapsed < writeTimeout-time.Second {
		t.Fatalf("the server closed after %v, before the write deadline", elapsed)
	}

	reply := make([]byte, 128)
	if n, err := clientConn.Read(reply); n != 0 || err == nil {
		t.Fatalf("blocked reader received %q, %v; want a silent close", reply[:n], err)
	}
}

func TestDASTHalfOpenSocketIsClosedAtTheHandshakeDeadline(t *testing.T) {
	server := startDASTServer(t)
	conn, err := net.DialTimeout("tcp", server.address, testTimeout)
	if err != nil {
		t.Fatalf("open loopback TCP connection: %v", err)
	}
	defer conn.Close()

	started := time.Now()
	if err := conn.SetReadDeadline(time.Now().Add(authTimeout + 2*time.Second)); err != nil {
		t.Fatalf("set deadline while waiting for server close: %v", err)
	}
	reply := make([]byte, 1)
	if n, err := conn.Read(reply); n != 0 || err == nil {
		t.Fatalf("half-open connection received %q, %v; want a silent close", reply[:n], err)
	}
	if elapsed := time.Since(started); elapsed < authTimeout-time.Second {
		t.Fatalf("the server closed after %v, before the handshake deadline", elapsed)
	}
}
