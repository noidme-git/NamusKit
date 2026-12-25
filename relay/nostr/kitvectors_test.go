package nostr_test

import (
	"encoding/json"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// proofOfWorkInput is an event's ID alone, or the five fields an event's ID covers.
type proofOfWorkInput struct {
	ID    *string         `json:"id"`
	Event json.RawMessage `json:"event"`
}

// proofOfWorkExpect is the work the kit reads: the leading zero bits of the ID; for an event also its ID, the target
// its first nonce tag commits, when it commits one, and the credit a relay that asks a commitment gives it, which the
// Pow rule's test reads (relay/policy/access).
type proofOfWorkExpect struct {
	LeadingZeroBits int             `json:"leadingZeroBits"`
	ID              *string         `json:"id"`
	Committed       *int            `json:"committed"`
	Credit          json.RawMessage `json:"credit"`
}

// Difficulty counts the leading zero bits the kit counts in every ID; and of every event, its ID is the one the kit
// works out, and CommittedTarget reads the target the kit reads from its first nonce tag, or none where the kit reads
// none. The kit has written the area, so a run without it fails.
func TestProofOfWorkVectors(t *testing.T) {
	vectors.Require(t, "proof-of-work").Run(t, func(t *testing.T, c vectors.Case) {
		var input proofOfWorkInput
		var expect proofOfWorkExpect
		c.Decode(t, &input, &expect)
		switch {
		case input.ID != nil && input.Event == nil && expect.ID == nil && expect.Committed == nil &&
			expect.Credit == nil:
			event := nostr.Event{ID: *input.ID}
			if got := event.Difficulty(); got != expect.LeadingZeroBits {
				t.Fatalf("Difficulty of %s = %d, want %d", event.ID, got, expect.LeadingZeroBits)
			}
		case input.ID == nil && input.Event != nil && expect.ID != nil && expect.Credit != nil:
			event, err := nostr.ParseRumor(input.Event)
			if err != nil {
				t.Fatalf("its event: %v", err)
			}
			if event.ID != *expect.ID {
				t.Fatalf("its ID is %s, want %s", event.ID, *expect.ID)
			}
			if got := event.Difficulty(); got != expect.LeadingZeroBits {
				t.Fatalf("Difficulty = %d, want %d", got, expect.LeadingZeroBits)
			}
			target, commits := event.CommittedTarget()
			switch {
			case expect.Committed == nil && commits:
				t.Fatalf("CommittedTarget = %d; want none", target)
			case expect.Committed != nil && (!commits || target != *expect.Committed):
				t.Fatalf("CommittedTarget = %d, %v; want %d", target, commits, *expect.Committed)
			}
		default:
			t.Fatal("the case gives neither an ID and its bits nor an event and its work")
		}
	})
}
