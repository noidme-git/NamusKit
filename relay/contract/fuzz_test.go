package contract_test

import (
	"encoding/json"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// FuzzParseTicketDraft reads any document as a ticket draft and holds ParseTicketDraft to what TicketDraft promises: a
// refusal within strict's bounds (testkit.CheckRefusal), and the zero draft with it; and a draft it takes, which
// Validate passes, and which MarshalJSON writes, within MaxDraftBytes, as one JSON value with no key twice, that
// ParseTicketDraft reads back as the same draft, at the same time in UTC, and that writes again the same. Its seeds
// hold every draft a unit table reads, and drafts at the edges: of MaxDraftBytes exactly and a byte more.
func FuzzParseTicketDraft(f *testing.F) {
	fixed := len(flaggedJSON) - len("bike-42")
	padded := func(size int) []byte {
		return []byte(strings.Replace(flaggedJSON, "bike-42", strings.Repeat("x", size-fixed), 1))
	}
	testkit.CheckSeeds(f, f.Name(), []byte(flaggedJSON), padded(contract.MaxDraftBytes),
		padded(contract.MaxDraftBytes+1))
	f.Fuzz(func(t *testing.T, raw []byte) {
		draft, err := contract.ParseTicketDraft(raw)
		testkit.CheckRefusal(t, err)
		if err != nil {
			if !reflect.DeepEqual(draft, contract.TicketDraft{}) {
				t.Errorf("refused a draft, giving %+v", draft)
			}
			return
		}
		if err := draft.Validate(); err != nil {
			t.Fatalf("took a draft Validate refuses: %v", err)
		}
		written, err := json.Marshal(draft)
		if err != nil || len(written) > contract.MaxDraftBytes {
			t.Fatalf("took a draft written as %d bytes, %v", len(written), err)
		}
		if read := testkit.ReadJSON(written); !read.IsOneValue || read.HasDuplicateKey {
			t.Errorf("written as %s, which isn't one JSON value with no key twice", written)
		}
		again, err := contract.ParseTicketDraft(written)
		if err != nil || !again.At.Equal(draft.At) || again.At.Location() != time.UTC {
			t.Fatalf("written as %s, it reads back as %+v, %v", written, again, err)
		}
		if twice, err := json.Marshal(again); err != nil || string(twice) != string(written) {
			t.Errorf("written as %s, then as %s, %v", written, twice, err)
		}
		again.At, draft.At = time.Time{}, time.Time{}
		if !reflect.DeepEqual(again, draft) {
			t.Errorf("read %+v; written, it reads back as %+v", draft, again)
		}
	})
}
