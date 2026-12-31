package access_test

import (
	"encoding/json"
	"strconv"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// workInput is a proof-of-work case's input: an event's ID alone, or the five fields an event's ID covers.
type workInput struct {
	ID    *string         `json:"id"`
	Event json.RawMessage `json:"event"`
}

// workExpect is the work the kit reads in a proof-of-work case: the zero bits the ID begins with, and for an event
// the credit it earns from a relay that asks a commitment. The event's ID and the target its nonce tag commits are
// relay/nostr's test's to check.
type workExpect struct {
	LeadingZeroBits int             `json:"leadingZeroBits"`
	Credit          *int            `json:"credit"`
	ID              json.RawMessage `json:"id"`
	Committed       json.RawMessage `json:"committed"`
}

// The pow rule counts the work of every case in the kit's proof-of-work area as the kit does: a floor that asks no
// commitment takes the event at the zero bits its ID begins with and refuses it at one bit more, and a floor that
// asks a commitment does the same at the event's credit. An ID alone stands in an event of alice's with no tags. The
// kit has written the area, so a run without it fails.
func TestProofOfWorkVectors(t *testing.T) {
	vectors.Require(t, "proof-of-work").Run(t, func(t *testing.T, c vectors.Case) {
		var given workInput
		var expect workExpect
		c.Decode(t, &given, &expect)
		var ev nostr.Event
		switch {
		case given.ID != nil && given.Event == nil && expect.Credit == nil:
			ev = event(1, *given.ID)
		case given.ID == nil && given.Event != nil && expect.Credit != nil:
			rumor, err := nostr.ParseRumor(given.Event)
			if err != nil {
				t.Fatalf("its event: %v", err)
			}
			ev = rumor
		default:
			t.Fatal("the case gives neither an ID and its bits nor an event and its credit")
		}
		checkFloorAt(t, ev, false, expect.LeadingZeroBits)
		if expect.Credit != nil {
			checkFloorAt(t, ev, true, *expect.Credit)
		}
	})
}

// checkFloorAt checks that the floor of ev's kind, asking a commitment when committed, takes ev when it asks work
// bits and refuses it when it asks one bit more, as far as a floor asks: from 1 bit to 256.
func checkFloorAt(t *testing.T, ev nostr.Event, committed bool, work int) {
	t.Helper()
	for _, asked := range []int{work, work + 1} {
		if asked < 1 || asked > 256 {
			continue
		}
		options := `{"floors":[{"kinds":[` + strconv.Itoa(int(ev.Kind)) + `],"minBits":` + strconv.Itoa(asked) +
			`,"committed":` + strconv.FormatBool(committed) + `}]}`
		got := chainOf(t, nil, powStep(options)).Decide(input(ev, "network:a", noon), &policytest.Facts{})
		switch {
		case got.Failed:
			t.Errorf("a floor of %d bits (committed %v) failed", asked, committed)
		case asked <= work && got.Action != policy.Accept:
			t.Errorf("a floor of %d bits (committed %v) answers %q; want it taken", asked, committed, got.String())
		case asked > work && (got.Action != policy.Reject || got.Reason.Code != nostr.CodeProofOfWork ||
			got.Reason.Rule != "pow"):
			t.Errorf("a floor of %d bits (committed %v) answers %q; want a pow refusal by the rule pow", asked,
				committed, got.String())
		}
	}
}
