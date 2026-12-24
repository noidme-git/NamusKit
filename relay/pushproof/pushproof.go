// Package pushproof checks the proof a push through a public pass carries. A public pass is one a person publishes
// for strangers, bound to their own Nostr key; so that a stranger can't push to them for free, each push through it
// cites a gift wrap (NIP-59, kind 1059) that the relay paired with the push relay accepted in the last ten minutes,
// addressed by its p tag to the key the pass is bound to, and each gift wrap proves one push. A push then costs a
// write to the relay, which the relay's own limits already pace.
//
// A Memory holds the gift wraps the relay accepted lately: each one's ID, its recipient and when the memory saw it.
// Its caller gives it each gift wrap as the relay accepts it, as a follower of the relay's live gift wraps on its own
// machine hands them on (package follow), and asks it to Check each push's proof against the key its pass is bound
// to. The memory reads no pass: the caller opens the pass, in whatever layout it has, and gives the key alone, which
// KeyFromSlice takes from the 32 bytes a pass carries.
//
// The memory keeps nothing older than its window, and holds at most a count of gift wraps: when more arrive, it
// forgets the ones it saw first, so a flood of gift wraps costs pushes their proofs, never the memory's bounds. A
// proof it no longer holds, for either reason, isn't seen. A push may come before the memory sees its gift wrap, as
// the follower hands a wrap on a moment after the relay accepts it, so a caller may check a proof that isn't seen
// again a moment later.
//
// A memory keeps counts of what it did, which its caller logs: the gift wraps it holds and those it forgot to stay
// within its count, and its checks' results. They are numbers only: a push through a public pass shows the push relay
// a key and a device together, so no key, proof or time of a check reaches a log through them.
//
// It works on values only: no I/O, no clock and no logging. The time comes in as a value. A Memory is safe for use by
// several goroutines at once, such as a follower's and a server's.
//
// Level: molecule.
package pushproof

import (
	"encoding/hex"
	"fmt"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Key is a Nostr public key as 32 bytes, BIP-340's x-only form: the key a pass is bound to, as a pass carries it,
// and a gift wrap's recipient, as its p tag gives it in hex.
type Key [32]byte

// KeyFromSlice is the key a pass is bound to, from the 32 bytes the pass carries, wherever its layout puts them. It
// returns ErrKey for any other count of bytes, and copies them, so the key doesn't change with the slice.
func KeyFromSlice(bound []byte) (Key, error) {
	if len(bound) != len(Key{}) {
		return Key{}, ErrKey
	}
	return Key(bound), nil
}

// Proof is what a push through a public pass cites: the ID of a gift wrap, as 32 bytes.
type Proof [32]byte

// Error is a refusal of the package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrNotSeen is a proof whose gift wrap the memory doesn't hold: the relay didn't accept it within the window, or
	// the memory forgot it to stay within its count.
	ErrNotSeen Error = "pushproof: a gift wrap not seen in the window"
	// ErrWrongKey is a proof whose gift wrap is addressed to another key than the pass is bound to.
	ErrWrongKey Error = "pushproof: a gift wrap to another key"
	// ErrUsed is a proof whose gift wrap proved a push already.
	ErrUsed Error = "pushproof: a gift wrap used already"
	// ErrKey is a bound key that isn't 32 bytes.
	ErrKey Error = "pushproof: a bound key that isn't 32 bytes"
	// ErrOptions is options no memory takes: a window or a count below zero.
	ErrOptions Error = "pushproof: options out of range"
)

// The bounds a memory keeps to when Options don't say.
const (
	// DefaultWindow is how long after it sees a gift wrap a memory holds it as a proof.
	DefaultWindow = 10 * time.Minute
	// DefaultCapacity is how many gift wraps a memory holds at most.
	DefaultCapacity = 100_000
)

// The kind of a gift wrap (NIP-59).
const giftWrap nostr.Kind = 1059

// Options say how long and how many gift wraps a memory holds. The zero value holds them for DefaultWindow, at most
// DefaultCapacity.
type Options struct {
	// Window is how long after it sees a gift wrap the memory holds it as a proof; zero means DefaultWindow.
	Window time.Duration
	// Capacity is how many gift wraps the memory holds at most; zero means DefaultCapacity. When a gift wrap arrives
	// while it holds that many, it forgets the one it saw first.
	Capacity int
}

// Counts are what a memory holds and has done, as numbers only, for its caller to log: the gift wraps it holds at a
// time, and, since it was made, those it forgot before their window ended and the results of its checks.
type Counts struct {
	// Held is how many gift wraps the memory holds, used or not.
	Held int
	// Dropped is how many gift wraps the memory forgot before their window ended, to stay within its count: proofs a
	// flood of gift wraps took away.
	Dropped int
	// Passed is how many proofs passed.
	Passed int
	// NotSeen is how many proofs the memory refused with ErrNotSeen.
	NotSeen int
	// WrongKey is how many proofs the memory refused with ErrWrongKey.
	WrongKey int
	// Used is how many proofs the memory refused with ErrUsed.
	Used int
}

// String renders the counts as one line of names and numbers, such as
// "held=2 dropped=0 passed=1 not-seen=0 wrong-key=0 used=0".
func (c Counts) String() string {
	return fmt.Sprintf("held=%d dropped=%d passed=%d not-seen=%d wrong-key=%d used=%d", c.Held, c.Dropped, c.Passed,
		c.NotSeen, c.WrongKey, c.Used)
}

// Memory holds the gift wraps a relay accepted lately, and checks proofs against them. Make one with New.
type Memory struct {
	window   time.Duration
	capacity int

	lock   sync.Mutex
	held   map[Proof]*sighting
	order  []Proof // the IDs held, in the order the memory saw them, the first first
	counts Counts  // what the memory has done; Held is counted when asked
}

// sighting is a gift wrap the memory holds: its recipient, when the memory saw it and whether it proved a push.
type sighting struct {
	recipient Key
	seen      time.Time
	used      bool
}

// New makes a memory that holds no gift wrap. It returns ErrOptions for options out of range.
func New(opts Options) (*Memory, error) {
	if opts.Window < 0 || opts.Capacity < 0 {
		return nil, ErrOptions
	}
	if opts.Window == 0 {
		opts.Window = DefaultWindow
	}
	if opts.Capacity == 0 {
		opts.Capacity = DefaultCapacity
	}
	return &Memory{window: opts.Window, capacity: opts.Capacity, held: map[Proof]*sighting{}}, nil
}

// Remember takes an event the relay accepted at now. The memory holds it when it's a gift wrap: of kind 1059, with
// an ID of 64 lowercase hex digits and one p tag, whose value is 64 lowercase hex digits, the form a reader's filter
// asks for; anything else it leaves. A gift wrap it holds already keeps the time it was first seen and whether it was
// used, so a wrap handed on again proves no more pushes, and later.
func (m *Memory) Remember(e nostr.Event, now time.Time) {
	wrapID, recipient, isWrap := readWrap(e)
	if !isWrap {
		return
	}
	m.lock.Lock()
	defer m.lock.Unlock()
	m.forgetExpired(now)
	if _, known := m.held[wrapID]; known {
		return
	}
	for len(m.order) >= m.capacity {
		delete(m.held, m.order[0])
		m.order = m.order[1:]
		m.counts.Dropped++
	}
	m.held[wrapID] = &sighting{recipient: recipient, seen: now}
	m.order = append(m.order, wrapID)
}

// Check checks the proof of a push through a pass bound to boundKey, at now. It returns nil when the memory holds the
// proof's gift wrap, seen at most the window before now, addressed to boundKey and not yet used, and marks it used;
// otherwise ErrNotSeen, ErrWrongKey or ErrUsed, and marks nothing.
func (m *Memory) Check(proof Proof, boundKey Key, now time.Time) error {
	m.lock.Lock()
	defer m.lock.Unlock()
	m.forgetExpired(now)
	wrap, known := m.held[proof]
	switch {
	case !known || m.expired(wrap, now):
		m.counts.NotSeen++
		return ErrNotSeen
	case wrap.used:
		m.counts.Used++
		return ErrUsed
	case wrap.recipient != boundKey:
		m.counts.WrongKey++
		return ErrWrongKey
	}
	wrap.used = true
	m.counts.Passed++
	return nil
}

// Counts are the memory's counts at now. It holds at most its count of gift wraps, and none seen longer than the
// window before now, unless a clock went back.
func (m *Memory) Counts(now time.Time) Counts {
	m.lock.Lock()
	defer m.lock.Unlock()
	m.forgetExpired(now)
	counts := m.counts
	counts.Held = len(m.order)
	return counts
}

// forgetExpired forgets the gift wraps seen longer than the window before now, from the first seen on, until one
// isn't. The lock must be held.
func (m *Memory) forgetExpired(now time.Time) {
	for len(m.order) > 0 && m.expired(m.held[m.order[0]], now) {
		delete(m.held, m.order[0])
		m.order = m.order[1:]
	}
}

// expired reports whether a gift wrap was seen longer than the window before now. Check asks it of the wrap it
// finds, too, as a wrap seen after the first one held, by a clock that went back, can outlast it.
func (m *Memory) expired(wrap *sighting, now time.Time) bool {
	return now.After(wrap.seen.Add(m.window))
}

// readWrap reads an event as a gift wrap: its ID and its recipient, and whether it is one the memory holds.
func readWrap(e nostr.Event) (Proof, Key, bool) {
	var wrapID Proof
	var recipient Key
	if e.Kind != giftWrap || !decodeHex(wrapID[:], e.ID) {
		return wrapID, recipient, false
	}
	recipients := e.TagValues("p")
	if len(recipients) != 1 || !decodeHex(recipient[:], recipients[0]) {
		return wrapID, recipient, false
	}
	return wrapID, recipient, true
}

// decodeHex decodes text, 64 lowercase hex digits, into out's 32 bytes, and reports whether it was that.
func decodeHex(out []byte, text string) bool {
	if len(text) != 2*len(out) {
		return false
	}
	for _, c := range []byte(text) {
		if !(c >= '0' && c <= '9' || c >= 'a' && c <= 'f') {
			return false
		}
	}
	_, err := hex.Decode(out, []byte(text))
	return err == nil
}
