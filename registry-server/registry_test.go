package main

import (
	"fmt"
	"strings"
	"testing"
)

func testID(n int) string {
	return fmt.Sprintf("%064x", n)
}

func TestPublishThenFetch(t *testing.T) {
	reg := NewRegistry()
	owner, recipient := testID(1), testID(2)

	if err := reg.Publish(owner, 1, recipient, "blob"); err != nil {
		t.Fatalf("publish: %v", err)
	}

	got, ok := reg.Fetch(owner, recipient)
	if !ok || got != "blob" {
		t.Fatalf("fetch returned %q, %v, want %q, true", got, ok, "blob")
	}
}

func TestFetchIsScopedToTheRecipient(t *testing.T) {
	reg := NewRegistry()
	owner, recipient, stranger := testID(1), testID(2), testID(3)

	if err := reg.Publish(owner, 1, recipient, "blob"); err != nil {
		t.Fatalf("publish: %v", err)
	}

	if _, ok := reg.Fetch(owner, stranger); ok {
		t.Fatal("a stranger fetched a blob published for someone else")
	}
	if _, ok := reg.Fetch(testID(4), recipient); ok {
		t.Fatal("fetch found a blob for an owner that published nothing")
	}
}

func TestPublishReplacesTheBlobForARecipient(t *testing.T) {
	reg := NewRegistry()
	owner, recipient := testID(1), testID(2)

	if err := reg.Publish(owner, 1, recipient, "old"); err != nil {
		t.Fatalf("publish: %v", err)
	}
	if err := reg.Publish(owner, 1, recipient, "new"); err != nil {
		t.Fatalf("publish: %v", err)
	}

	if got, _ := reg.Fetch(owner, recipient); got != "new" {
		t.Fatalf("fetch returned %q, want %q", got, "new")
	}
}

func TestRemoveConnDropsOnlyItsOwnBlobs(t *testing.T) {
	reg := NewRegistry()
	owner := testID(1)
	first, second := testID(2), testID(3)

	if err := reg.Publish(owner, 1, first, "from-conn-1"); err != nil {
		t.Fatalf("publish: %v", err)
	}
	if err := reg.Publish(owner, 2, second, "from-conn-2"); err != nil {
		t.Fatalf("publish: %v", err)
	}

	reg.RemoveConn(owner, 1)

	if _, ok := reg.Fetch(owner, first); ok {
		t.Fatal("the blob of the closed connection is still there")
	}
	if got, ok := reg.Fetch(owner, second); !ok || got != "from-conn-2" {
		t.Fatalf("the blob of the open connection is gone: %q, %v", got, ok)
	}
}

func TestOldConnectionClosingKeepsTheNewConnectionsBlob(t *testing.T) {
	reg := NewRegistry()
	owner, contact := testID(1), testID(2)

	if err := reg.Publish(owner, 1, contact, "wifi-address"); err != nil {
		t.Fatalf("publish on connection 1: %v", err)
	}
	if err := reg.Publish(owner, 2, contact, "cellular-address"); err != nil {
		t.Fatalf("publish on connection 2: %v", err)
	}

	reg.RemoveConn(owner, 1)

	got, ok := reg.Fetch(owner, contact)
	if !ok || got != "cellular-address" {
		t.Fatalf("after connection 1 closed, fetch returned %q, %v, want %q, true", got, ok, "cellular-address")
	}
}

func TestNewConnectionClosingKeepsTheOldConnectionsBlob(t *testing.T) {
	reg := NewRegistry()
	owner, contact := testID(1), testID(2)

	if err := reg.Publish(owner, 1, contact, "wifi-address"); err != nil {
		t.Fatalf("publish on connection 1: %v", err)
	}
	if err := reg.Publish(owner, 2, contact, "cellular-address"); err != nil {
		t.Fatalf("publish on connection 2: %v", err)
	}

	reg.RemoveConn(owner, 2)

	got, ok := reg.Fetch(owner, contact)
	if !ok || got != "wifi-address" {
		t.Fatalf("after connection 2 closed, fetch returned %q, %v, want %q, true", got, ok, "wifi-address")
	}
}

func TestFetchReturnsTheNewestPublish(t *testing.T) {
	reg := NewRegistry()
	owner, contact := testID(1), testID(2)

	steps := []struct {
		conn uint64
		blob string
	}{
		{1, "wifi-address"},
		{2, "cellular-address"},
		{1, "wifi-address-again"},
	}
	for _, s := range steps {
		if err := reg.Publish(owner, s.conn, contact, s.blob); err != nil {
			t.Fatalf("publish %q on connection %d: %v", s.blob, s.conn, err)
		}
		if got, _ := reg.Fetch(owner, contact); got != s.blob {
			t.Fatalf("after publishing %q on connection %d, fetch returned %q", s.blob, s.conn, got)
		}
	}

	reg.RemoveConn(owner, 1)

	if got, _ := reg.Fetch(owner, contact); got != "cellular-address" {
		t.Fatalf("after connection 1 closed, fetch returned %q, want %q", got, "cellular-address")
	}
}

func TestRepublishOnOneConnectionKeepsOneEntry(t *testing.T) {
	reg := NewRegistry()
	owner, contact := testID(1), testID(2)

	for i := 0; i < 10; i++ {
		if err := reg.Publish(owner, 1, contact, fmt.Sprintf("blob-%d", i)); err != nil {
			t.Fatalf("publish %d: %v", i, err)
		}
	}

	if n := len(reg.blobs[owner][contact]); n != 1 {
		t.Fatalf("one connection republishing holds %d entries, want 1", n)
	}
}

func TestFetchFallsBackPastEveryClosedConnection(t *testing.T) {
	reg := NewRegistry()
	owner, contact := testID(1), testID(2)

	for conn := uint64(1); conn <= 6; conn++ {
		if err := reg.Publish(owner, conn, contact, fmt.Sprintf("blob-%d", conn)); err != nil {
			t.Fatalf("publish on connection %d: %v", conn, err)
		}
	}
	for conn := uint64(6); conn >= 2; conn-- {
		reg.RemoveConn(owner, conn)
	}

	if got, ok := reg.Fetch(owner, contact); !ok || got != "blob-1" {
		t.Fatalf("with only connection 1 open, fetch returned %q, %v, want %q, true", got, ok, "blob-1")
	}
}

func TestRemoveConnLeavesNoEmptyRecipient(t *testing.T) {
	reg := NewRegistry()
	owner, first, second := testID(1), testID(2), testID(3)

	if err := reg.Publish(owner, 1, first, "blob"); err != nil {
		t.Fatalf("publish: %v", err)
	}
	if err := reg.Publish(owner, 2, second, "blob"); err != nil {
		t.Fatalf("publish: %v", err)
	}

	reg.RemoveConn(owner, 1)

	if _, ok := reg.blobs[owner][first]; ok {
		t.Fatal("a recipient with no blob left is still in the registry")
	}
}

func TestRemoveConnLeavesNoEmptyOwner(t *testing.T) {
	reg := NewRegistry()
	owner := testID(1)

	if err := reg.Publish(owner, 1, testID(2), "blob"); err != nil {
		t.Fatalf("publish: %v", err)
	}

	reg.RemoveConn(owner, 1)

	if _, ok := reg.blobs[owner]; ok {
		t.Fatal("an owner with no blob left is still in the registry")
	}
}

func TestRemoveConnOnAnUnknownOwnerDoesNothing(t *testing.T) {
	reg := NewRegistry()

	reg.RemoveConn(testID(1), 1)

	if len(reg.blobs) != 0 {
		t.Fatal("removing an unknown owner created an entry")
	}
}

func TestRecipientCapIsPerOwnerAcrossConnections(t *testing.T) {
	reg := NewRegistry()
	owner := testID(1)

	for i := 0; i < maxRecipientsPerOwner; i++ {
		conn := uint64(1 + i%2)
		if err := reg.Publish(owner, conn, testID(100+i), "blob"); err != nil {
			t.Fatalf("publish %d: %v", i, err)
		}
	}

	if err := reg.Publish(owner, 3, testID(1000), "blob"); err != errTooManyRecipients {
		t.Fatalf("a new recipient past the cap returned %v, want %v", err, errTooManyRecipients)
	}

	if err := reg.Publish(owner, 3, testID(100), "replacement"); err != nil {
		t.Fatalf("replacing an existing recipient at the cap failed: %v", err)
	}
}

func TestValidID(t *testing.T) {
	cases := []struct {
		name string
		id   string
		want bool
	}{
		{"64 hex characters", testID(1), true},
		{"too short", strings.Repeat("a", idLen-1), false},
		{"too long", strings.Repeat("a", idLen+1), false},
		{"not hexadecimal", strings.Repeat("g", idLen), false},
		{"empty", "", false},
	}

	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if got := ValidID(c.id); got != c.want {
				t.Fatalf("ValidID(%q) = %v, want %v", c.id, got, c.want)
			}
		})
	}
}
