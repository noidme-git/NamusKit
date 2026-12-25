package nostr_test

import (
	"encoding/json"
	"testing"
	"time"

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

// reasonInput is a relay's answer to an event, and the held pattern of the plan the kit reads it under, when the plan
// has one.
type reasonInput struct {
	Message string          `json:"message"`
	Held    json.RawMessage `json:"held"`
}

// reasonExpect is what the kit reads an answer as: its code, its words, its rule and the rule's field, and the wait it
// asks for in whole seconds, each left out when the answer has none. Whether the rule is a quota, and what the answer
// means for its sender, are the kit's own reading, decided by its plan rather than by the answer's text: a relay
// writes the text, so the test reads them only to read the case whole.
type reasonExpect struct {
	Code         *string         `json:"code"`
	Words        string          `json:"words"`
	Rule         *string         `json:"rule"`
	Field        *string         `json:"field"`
	RetryAfter   *int64          `json:"retryAfter"`
	LimitReached json.RawMessage `json:"limitReached"`
	Meaning      json.RawMessage `json:"meaning"`
}

// ParseReason reads every answer the kit reads with a code as the kit reads it, its code, words, rule, field and wait,
// and String renders it back byte for byte, a relay's own Validate taking it; brackets the kit reads as words, such as
// a retry of 0 or a second element, are words to it too. An answer the kit reads with no code is no reason a relay
// writes: ParseReason refuses it, and the kit reads nothing from it but its words. The kit has written the area, so a
// run without it fails.
func TestReasonVectors(t *testing.T) {
	vectors.Require(t, "reasons").Run(t, func(t *testing.T, c vectors.Case) {
		var input reasonInput
		var expect reasonExpect
		c.Decode(t, &input, &expect)
		got, err := nostr.ParseReason(input.Message)
		if expect.Code == nil {
			if expect.Words != input.Message || expect.Rule != nil || expect.Field != nil || expect.RetryAfter != nil {
				t.Fatal("the kit reads an answer with no code as more than its words")
			}
			if err != nostr.NotAReason {
				t.Fatalf("ParseReason = %+v, %v; the kit reads no code, so want NotAReason", got, err)
			}
			return
		}
		if err != nil {
			t.Fatalf("ParseReason: %v; the kit reads the code %q", err, *expect.Code)
		}
		want := nostr.Reason{Code: nostr.Code(*expect.Code), Words: expect.Words}
		if expect.Rule != nil {
			want.Rule = *expect.Rule
		}
		if expect.Field != nil {
			want.Field = *expect.Field
		}
		if expect.RetryAfter != nil {
			want.Retry = time.Duration(*expect.RetryAfter) * time.Second
		}
		if got != want {
			t.Fatalf("ParseReason = %+v, want %+v", got, want)
		}
		if text := got.String(); text != input.Message {
			t.Fatalf("String = %q, want the answer %q", text, input.Message)
		}
		if err := got.Validate(); err != nil {
			t.Fatalf("Validate: %v", err)
		}
	})
}
