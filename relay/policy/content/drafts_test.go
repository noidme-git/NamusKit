package content_test

import (
	"reflect"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
)

// TestAFlagOpensADraftWithTheRuleAndTheFieldAndNoText: a listing with a watched word in its title is accepted, and
// once the chain has accepted it, the rule opens one draft about it: the event, the rule and class that found the
// word and the field it's in, the entry's clock class, the policy as its source, the time the relay decided, and the
// author's key and the listing's address. The draft, as the spool writes it, holds none of the listing's text.
func TestAFlagOpensADraftWithTheRuleAndTheFieldAndNoText(t *testing.T) {
	var box inbox
	c := chainOf(t, box.open, rule(standard))
	const title, text = "a quibbet, boxed, zorb's own", "used twice by flim, kept in the shed"
	in := alice.Input(listing("bike-1", title, text, []string{"summary", "spare parts too"}), noon)
	if got := answer(decide(c, &policytest.Facts{}, seeded(t, in))); got != "accept" {
		t.Fatalf("got %q, want it accepted", got)
	}
	key := alice.Signer.PublicKey()
	want := []contract.TicketDraft{{
		Subject:  contract.Ref{Type: contract.RefEvent, Value: in.Event.ID},
		ReasonID: "content.watched", Field: "title", Class: "standard", Source: "policy", At: noon,
		Refs: []contract.Ref{{Type: contract.RefKey, Value: key},
			{Type: contract.RefAddress, Value: "30402:" + key + ":bike-1"}},
	}}
	if !reflect.DeepEqual(box.drafts, want) {
		t.Fatalf("got drafts %+v, want %+v", box.drafts, want)
	}
	written, err := box.drafts[0].MarshalJSON()
	if err != nil {
		t.Fatalf("the draft doesn't validate: %v", err)
	}
	for _, part := range []string{"quibbet", title, text, "spare parts", "zorb", "flim", "boxed"} {
		if strings.Contains(string(written), part) {
			t.Errorf("the draft %s holds the listing's text %q", written, part)
		}
	}
}

// TestAFlagsDraftIsOneTheSpoolTakesHoweverLongTheListingsIdentifier: a sender chooses its listing's d, so a listing
// flagged under one as long as a whole draft may be still opens a draft that reads back: about the event, naming its
// author, and leaving out the address it has no room for.
func TestAFlagsDraftIsOneTheSpoolTakesHoweverLongTheListingsIdentifier(t *testing.T) {
	var box inbox
	c := chainOf(t, box.open, rule(standard))
	in := alice.Input(listing(strings.Repeat("s", contract.MaxDraftBytes), "a quibbet", "boxed"), noon)
	if got := answer(decide(c, &policytest.Facts{}, seeded(t, in))); got != "accept" {
		t.Fatalf("got %q, want it accepted", got)
	}
	want := []contract.TicketDraft{{
		Subject:  contract.Ref{Type: contract.RefEvent, Value: in.Event.ID},
		ReasonID: "content.watched", Field: "title", Class: "standard", Source: "policy", At: noon,
		Refs: []contract.Ref{{Type: contract.RefKey, Value: alice.Signer.PublicKey()}},
	}}
	if len(box.drafts) != 1 {
		t.Fatalf("got %d drafts, want one", len(box.drafts))
	}
	if err := box.drafts[0].Validate(); err != nil {
		t.Errorf("the spool refuses the draft: %v", err)
	}
	if !reflect.DeepEqual(box.drafts, want) {
		t.Errorf("got a draft with %d references, want %+v", len(box.drafts[0].Refs), want)
	}
}

// TestAFlagOpensOneDraftForEachClassAndField: however often the screen finds a flagged class in one field, the rule
// opens one draft for it there, in the order the fields are read; and a note, which has no address, names its
// author alone.
func TestAFlagOpensOneDraftForEachClassAndField(t *testing.T) {
	var box inbox
	c := chainOf(t, box.open, rule(standard))
	in := alice.Input(listing("lamp-1", "quibbet quibbet", "a quibbet, and a QUIBBET"), noon)
	decide(c, &policytest.Facts{}, seeded(t, in))
	var got []string
	for _, draft := range box.drafts {
		got = append(got, draft.ReasonID+"@"+draft.Field)
	}
	if want := []string{"content.watched@content", "content.watched@title"}; !reflect.DeepEqual(got, want) {
		t.Errorf("got drafts for %q, want %q", got, want)
	}

	box.drafts = nil
	decide(c, &policytest.Facts{}, seeded(t, alice.Input(note("a quibbet"), noon)))
	want := []contract.Ref{{Type: contract.RefKey, Value: alice.Signer.PublicKey()}}
	if len(box.drafts) != 1 || !reflect.DeepEqual(box.drafts[0].Refs, want) {
		t.Errorf("got drafts %+v, want one naming %v", box.drafts, want)
	}
}

// TestADraftWaitsForTheChainsAcceptance: a flagged event that the rule itself holds or refuses, or that a later rule
// refuses, opens no draft, since only an accepted event's flags reach a moderator; nor does the next event, accepted,
// open the refused one's. One a moderator approved, which the relay imports, opens none: a moderator has seen it.
func TestADraftWaitsForTheChainsAcceptance(t *testing.T) {
	refusesLaterOn := `{"id": "later", "screen": "@lists/screen.json", "fields": [{"kinds": [1], "content": true}],
	  "on": [{"classes": ["unmapped"], "action": "reject"}]}`
	var box inbox
	c := chainOf(t, box.open, rule(standard), rule(refusesLaterOn))
	f := &policytest.Facts{}
	for _, test := range []struct {
		text, want string
	}{
		{"a quibbet and a zorblat", "hold " + heldListed},
		{"a quibbet, call 1234 5678", "reject " + refusedContact},
		{"a quibbet and a glimmet", "reject invalid: this text isn't allowed [later.unmapped@content]"},
		{"a lamp", "accept"},
	} {
		if got := answer(decide(c, f, seeded(t, alice.Input(note(test.text), noon)))); got != test.want {
			t.Errorf("%q: got %q, want %q", test.text, got, test.want)
		}
	}
	if len(box.drafts) != 0 {
		t.Errorf("got drafts %+v, want none", box.drafts)
	}

	approved := alice.Input(note("a quibbet, approved"), noon)
	f.Holds = map[string]policytest.Held{approved.Event.ID: {Input: approved,
		Reasons: []nostr.Reason{policy.HoldFor("new-key").Reason}, Approved: true}}
	if got := answer(decide(c, f, seeded(t, approved))); got != "accept" {
		t.Errorf("the approved event: got %q, want it accepted", got)
	}
	if len(box.drafts) != 0 {
		t.Errorf("the approved event opened drafts %+v", box.drafts)
	}
}
