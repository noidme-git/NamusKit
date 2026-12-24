package pushproof_test

import (
	"encoding/hex"
	"errors"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/pushproof"
)

// TestCountsHoldNumbersOnly has a memory take gift wraps and check a proof of each kind, then logs what a caller logs
// of it: its counts, and the refusals Check gave. The lines hold numbers and fixed words: never a key a pass is bound
// to, nor a proof.
func TestCountsHoldNumbersOnly(t *testing.T) {
	seller, other := key(0xab), key(0xcd)
	memory := newMemory(t, pushproof.Options{Capacity: 2})
	memory.Remember(wrap(1, seller), start())
	memory.Remember(wrap(2, seller), start())
	memory.Remember(wrap(3, seller), start()) // the memory is full, so it forgets wrap 1

	var lines []string
	for _, c := range []check{
		{proof(2), seller, time.Minute, nil},
		{proof(2), seller, time.Minute, pushproof.ErrUsed},
		{proof(3), other, time.Minute, pushproof.ErrWrongKey},
		{proof(1), seller, time.Minute, pushproof.ErrNotSeen},
		{proof(9), seller, time.Minute, pushproof.ErrNotSeen},
	} {
		err := memory.Check(c.proof, c.key, start().Add(c.after))
		if !errors.Is(err, c.want) {
			t.Errorf("check of %x: got %v, want %v", c.proof[:4], err, c.want)
		}
		if err != nil {
			lines = append(lines, fmt.Sprintf("push: a proof refused: %v", err))
		}
	}
	counts := memory.Counts(start().Add(time.Minute))
	lines = append(lines, fmt.Sprintf("push: proofs %v", counts), fmt.Sprintf("push: proofs %#v", counts))

	want := "held=2 dropped=1 passed=1 not-seen=2 wrong-key=1 used=1"
	if got := counts.String(); got != want {
		t.Errorf("counts %q, want %q", got, want)
	}
	never := map[string]string{"the seller's key": hexOf(seller), "another key": hexOf(other)}
	for n := range 10 {
		never[fmt.Sprintf("proof %d", n)] = hexOf(proof(n))
	}
	for _, line := range lines {
		for what, text := range never {
			if strings.Contains(line, text) || strings.Contains(line, text[:16]) {
				t.Errorf("a line holds %s: %q", what, line)
			}
		}
	}

	later := memory.Counts(start().Add(time.Hour))
	if later.Held != 0 || later.Dropped != 1 || later.Passed != 1 {
		t.Errorf("an hour on, counts %v; want none held, and what was done kept", later)
	}
}

// hexOf is 32 bytes as 64 lowercase hex digits, as an event's ID and its p tag give them.
func hexOf(b [32]byte) string {
	return hex.EncodeToString(b[:])
}
