package pushproof_test

import (
	"bytes"
	"encoding/hex"
	"errors"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/pushproof"
)

// start is the time the tests' memories first see a gift wrap.
func start() time.Time {
	return time.Date(2026, 12, 24, 9, 0, 0, 0, time.UTC)
}

// The kinds the tests make events of.
const (
	giftWrap nostr.Kind = 1059
	note     nostr.Kind = 1
)

// key is a test key: 32 bytes of n. The check compares keys, so a key here needn't be a point on the curve.
func key(n byte) pushproof.Key {
	return pushproof.Key(bytes.Repeat([]byte{n}, 32))
}

// proof is the proof that cites the test gift wrap n: the 32 bytes of its ID.
func proof(n int) pushproof.Proof {
	var p pushproof.Proof
	if _, err := hex.Decode(p[:], []byte(id(n))); err != nil {
		panic(err)
	}
	return p
}

// id is the test event n's ID: n in 64 hex digits.
func id(n int) string {
	return fmt.Sprintf("%064x", n)
}

// wrap is the test gift wrap n, addressed to recipient by its one p tag, as 64 lowercase hex digits. Nothing here
// checks signatures, so it carries none that verifies; its created_at is two days back, as NIP-59 backdates a wrap.
func wrap(n int, recipient pushproof.Key) nostr.Event {
	return nostr.Event{ID: id(n), PubKey: strings.Repeat("a", 64), CreatedAt: start().Add(-48 * time.Hour).Unix(),
		Kind: giftWrap, Tags: [][]string{{"p", hex.EncodeToString(recipient[:])}}, Sig: strings.Repeat("0", 128)}
}

// newMemory makes a memory with opts, failing the test if it can't.
func newMemory(t *testing.T, opts pushproof.Options) *pushproof.Memory {
	t.Helper()
	memory, err := pushproof.New(opts)
	if err != nil {
		t.Fatal(err)
	}
	return memory
}

// check is one Check a test makes: the proof, the key the pass is bound to, how long after start, and what it gives.
type check struct {
	proof pushproof.Proof
	key   pushproof.Key
	after time.Duration
	want  error
}

// run has memory check each in turn, and reports each that gives what it shouldn't.
func run(t *testing.T, memory *pushproof.Memory, checks []check) {
	t.Helper()
	for index, c := range checks {
		if got := memory.Check(c.proof, c.key, start().Add(c.after)); !errors.Is(got, c.want) {
			t.Errorf("check %d, %v after: got %v, want %v", index+1, c.after, got, c.want)
		}
	}
}

func TestCheck(t *testing.T) {
	seller, other := key(1), key(2)
	tests := []struct {
		name   string
		checks []check
	}{
		{"a wrap to the bound key, just seen", []check{{proof(1), seller, 0, nil}}},
		{"a wrap to the bound key, seen nine minutes ago", []check{{proof(1), seller, 9 * time.Minute, nil}}},
		{"a wrap to the bound key, seen ten minutes ago", []check{{proof(1), seller, 10 * time.Minute, nil}}},
		{"an expired wrap, seen just over ten minutes ago", []check{
			{proof(1), seller, 10*time.Minute + time.Nanosecond, pushproof.ErrNotSeen}}},
		{"an expired wrap, seen an hour ago", []check{{proof(1), seller, time.Hour, pushproof.ErrNotSeen}}},
		{"a wrap never seen", []check{{proof(9), seller, 0, pushproof.ErrNotSeen}}},
		{"a wrap to another key", []check{{proof(1), other, 0, pushproof.ErrWrongKey}}},
		{"a wrap used once already", []check{
			{proof(1), seller, 0, nil},
			{proof(1), seller, time.Minute, pushproof.ErrUsed}}},
		{"a wrap used, then expired", []check{
			{proof(1), seller, 0, nil},
			{proof(1), seller, 11 * time.Minute, pushproof.ErrNotSeen}}},
		{"a wrong key doesn't use the wrap up", []check{
			{proof(1), other, 0, pushproof.ErrWrongKey},
			{proof(1), seller, time.Minute, nil}}},
		{"a wrap refused for its key, then used", []check{
			{proof(1), seller, 0, nil},
			{proof(1), other, time.Minute, pushproof.ErrUsed}}},
		{"each wrap proves one push", []check{
			{proof(1), seller, 0, nil},
			{proof(2), seller, 0, nil},
			{proof(2), seller, 0, pushproof.ErrUsed}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			memory := newMemory(t, pushproof.Options{})
			memory.Remember(wrap(1, seller), start())
			memory.Remember(wrap(2, seller), start())
			run(t, memory, test.checks)
		})
	}
}

// retagged is the test gift wrap n with tags in place of its own.
func retagged(n int, tags ...[]string) nostr.Event {
	e := wrap(n, key(0xab))
	e.Tags = tags
	return e
}

func TestRememberHoldsGiftWrapsOnly(t *testing.T) {
	seller := key(0xab) // hex digits with letters, so its upper case differs
	sellerHex := hex.EncodeToString(seller[:])
	tests := []struct {
		name  string
		event nostr.Event
		want  error
	}{
		{"a gift wrap", wrap(1, seller), nil},
		{"a gift wrap with other tags beside its p", retagged(1, []string{"expiration", "1767225600"},
			[]string{"p", sellerHex, "wss://relay.example.com"}), nil},
		{"another kind", func() nostr.Event { e := wrap(1, seller); e.Kind = note; return e }(), pushproof.ErrNotSeen},
		{"no p tag", retagged(1), pushproof.ErrNotSeen},
		{"a p tag with no value", retagged(1, []string{"p"}), pushproof.ErrNotSeen},
		{"two p tags", retagged(1, []string{"p", sellerHex}, []string{"p", sellerHex}), pushproof.ErrNotSeen},
		{"a p in upper case", retagged(1, []string{"p", strings.ToUpper(sellerHex)}), pushproof.ErrNotSeen},
		{"a p too short", retagged(1, []string{"p", sellerHex[2:]}), pushproof.ErrNotSeen},
		{"a p that isn't hex", retagged(1, []string{"p", "z" + sellerHex[1:]}), pushproof.ErrNotSeen},
		{"an ID in upper case", func() nostr.Event {
			e := wrap(10, seller)
			e.ID = strings.ToUpper(e.ID)
			return e
		}(), pushproof.ErrNotSeen},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			memory := newMemory(t, pushproof.Options{})
			memory.Remember(test.event, start())
			wrapID := proof(1)
			if test.event.ID != id(1) {
				wrapID = proof(10)
			}
			if got := memory.Check(wrapID, seller, start()); !errors.Is(got, test.want) {
				t.Errorf("got %v, want %v", got, test.want)
			}
		})
	}
}

func TestRememberKeepsTheFirstSighting(t *testing.T) {
	seller := key(1)
	t.Run("the window runs from the first sighting", func(t *testing.T) {
		memory := newMemory(t, pushproof.Options{})
		memory.Remember(wrap(1, seller), start())
		memory.Remember(wrap(1, seller), start().Add(9*time.Minute))
		run(t, memory, []check{{proof(1), seller, 11 * time.Minute, pushproof.ErrNotSeen}})
	})
	t.Run("a used wrap handed on again stays used", func(t *testing.T) {
		memory := newMemory(t, pushproof.Options{})
		memory.Remember(wrap(1, seller), start())
		run(t, memory, []check{{proof(1), seller, 0, nil}})
		memory.Remember(wrap(1, seller), start().Add(time.Minute))
		run(t, memory, []check{{proof(1), seller, 2 * time.Minute, pushproof.ErrUsed}})
	})
	t.Run("a wrap handed on again to another key keeps its first", func(t *testing.T) {
		memory := newMemory(t, pushproof.Options{})
		memory.Remember(wrap(1, seller), start())
		memory.Remember(wrap(1, key(2)), start())
		run(t, memory, []check{{proof(1), key(2), 0, pushproof.ErrWrongKey}, {proof(1), seller, 0, nil}})
	})
}

func TestMemoryIsBounded(t *testing.T) {
	seller := key(1)
	t.Run("nothing older than the window is held", func(t *testing.T) {
		memory := newMemory(t, pushproof.Options{})
		for n := range 5 {
			memory.Remember(wrap(n, seller), start().Add(time.Duration(n)*time.Minute))
		}
		if got := memory.Counts(start().Add(4 * time.Minute)).Held; got != 5 {
			t.Errorf("holds %d at the last sighting, want 5", got)
		}
		if got := memory.Counts(start().Add(12*time.Minute + time.Second)).Held; got != 2 {
			t.Errorf("holds %d just over ten minutes after the third, want 2", got)
		}
		if got := memory.Counts(start().Add(15 * time.Minute)).Held; got != 0 {
			t.Errorf("holds %d after the window, want 0", got)
		}
	})
	t.Run("a full memory forgets the wrap it saw first", func(t *testing.T) {
		memory := newMemory(t, pushproof.Options{Capacity: 2})
		memory.Remember(wrap(1, seller), start())
		memory.Remember(wrap(2, seller), start().Add(time.Second))
		memory.Remember(wrap(3, seller), start().Add(2*time.Second))
		if got := memory.Counts(start().Add(2 * time.Second)).Held; got != 2 {
			t.Errorf("holds %d, want its capacity, 2", got)
		}
		run(t, memory, []check{
			{proof(1), seller, 3 * time.Second, pushproof.ErrNotSeen},
			{proof(2), seller, 3 * time.Second, nil},
			{proof(3), seller, 3 * time.Second, nil}})
	})
	t.Run("a shorter window", func(t *testing.T) {
		memory := newMemory(t, pushproof.Options{Window: time.Minute})
		memory.Remember(wrap(1, seller), start())
		memory.Remember(wrap(2, seller), start())
		run(t, memory, []check{
			{proof(1), seller, time.Minute, nil},
			{proof(2), seller, time.Minute + time.Nanosecond, pushproof.ErrNotSeen}})
	})
	t.Run("a wrap seen after a clock went back expires by its own time", func(t *testing.T) {
		memory := newMemory(t, pushproof.Options{})
		memory.Remember(wrap(1, seller), start())
		memory.Remember(wrap(2, seller), start().Add(-5*time.Minute))
		run(t, memory, []check{{proof(2), seller, 6 * time.Minute, pushproof.ErrNotSeen}})
	})
}

func TestNewRefusesOptionsOutOfRange(t *testing.T) {
	for _, opts := range []pushproof.Options{{Window: -time.Second}, {Capacity: -1}} {
		if _, err := pushproof.New(opts); !errors.Is(err, pushproof.ErrOptions) {
			t.Errorf("New(%+v) returned %v, want ErrOptions", opts, err)
		}
	}
}

// TestCheckAssumesNoPassLayout reads the bound key from two pass layouts the tests make up, as the push relay reads
// whichever its passes have: an alert-only pass within 256 bytes, and a pass of a new size. Each gives the key as the
// 32 bytes it carries, and the check takes it from either.
func TestCheckAssumesNoPassLayout(t *testing.T) {
	seller := key(0xab)
	alertOnly := make([]byte, 256)
	copy(alertOnly[160:], seller[:])
	newSize := make([]byte, 384)
	copy(newSize[8:], seller[:])
	layouts := []struct {
		name  string
		bound []byte
	}{
		{"an alert-only pass", alertOnly[160:192]},
		{"a pass of a new size", newSize[8:40]},
	}
	for _, layout := range layouts {
		t.Run(layout.name, func(t *testing.T) {
			boundKey, err := pushproof.KeyFromSlice(layout.bound)
			if err != nil {
				t.Fatal(err)
			}
			memory := newMemory(t, pushproof.Options{})
			memory.Remember(wrap(1, seller), start())
			if err := memory.Check(proof(1), boundKey, start()); err != nil {
				t.Errorf("got %v, want nil", err)
			}
		})
	}
}

func TestKeyFromSliceTakesExactly32Bytes(t *testing.T) {
	for _, size := range []int{0, 31, 33, 64} {
		if _, err := pushproof.KeyFromSlice(make([]byte, size)); !errors.Is(err, pushproof.ErrKey) {
			t.Errorf("%d bytes: got %v, want ErrKey", size, err)
		}
	}
	bound := bytes.Repeat([]byte{7}, 32)
	got, err := pushproof.KeyFromSlice(bound)
	if err != nil || got != key(7) {
		t.Errorf("32 bytes: got %x, %v; want %x", got, err, key(7))
	}
	bound[0] = 8
	if got != key(7) {
		t.Error("the key shares the slice's bytes, so a change to the slice changes it")
	}
}
