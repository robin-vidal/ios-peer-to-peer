package main

import (
	"encoding/hex"
	"errors"
	"sync"
)

const (
	idLen = 64

	maxRecipientsPerOwner = 64
)

var errTooManyRecipients = errors.New("too-many-recipients")

type entry struct {
	conn uint64
	blob string
}

type Registry struct {
	mu    sync.RWMutex
	blobs map[string]map[string][]entry
}

func NewRegistry() *Registry {
	return &Registry{blobs: make(map[string]map[string][]entry)}
}

func (r *Registry) Publish(owner string, conn uint64, recipient, blob string) error {
	r.mu.Lock()
	defer r.mu.Unlock()

	byRecipient, ok := r.blobs[owner]
	if ok {
		_, exists := byRecipient[recipient]
		if !exists && len(byRecipient) >= maxRecipientsPerOwner {
			return errTooManyRecipients
		}
	} else {
		byRecipient = make(map[string][]entry)
		r.blobs[owner] = byRecipient
	}

	kept := withoutConn(byRecipient[recipient], conn)
	byRecipient[recipient] = append(kept, entry{conn: conn, blob: blob})
	return nil
}

func (r *Registry) Fetch(owner, recipient string) (string, bool) {
	r.mu.RLock()
	defer r.mu.RUnlock()

	entries := r.blobs[owner][recipient]
	if len(entries) == 0 {
		return "", false
	}
	return entries[len(entries)-1].blob, true
}

func (r *Registry) RemoveConn(owner string, conn uint64) {
	r.mu.Lock()
	defer r.mu.Unlock()

	byRecipient, ok := r.blobs[owner]
	if !ok {
		return
	}

	for recipient, entries := range byRecipient {
		kept := withoutConn(entries, conn)
		if len(kept) == 0 {
			delete(byRecipient, recipient)
		} else {
			byRecipient[recipient] = kept
		}
	}

	if len(byRecipient) == 0 {
		delete(r.blobs, owner)
	}
}

func withoutConn(entries []entry, conn uint64) []entry {
	kept := make([]entry, 0, len(entries)+1)
	for _, e := range entries {
		if e.conn != conn {
			kept = append(kept, e)
		}
	}
	return kept
}

func ValidID(id string) bool {
	if len(id) != idLen {
		return false
	}
	_, err := hex.DecodeString(id)
	return err == nil
}
