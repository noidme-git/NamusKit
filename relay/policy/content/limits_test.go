package content_test

import (
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
)

// TestFindingsTheRuleDoesntActOnDontCrowdOutThoseItDoes: the screen gives at most 100 findings, and counts only
// those an entry of the rule acts on, so however many findings it passes over come first, of a class no entry maps,
// of a class outside its entry's fields, or from a key its entry exempts, the contact details after them are refused.
func TestFindingsTheRuleDoesntActOnDontCrowdOutThoseItDoes(t *testing.T) {
	const atAbout = "reject invalid: contact details aren't allowed [content.contact@about]"
	tests := []struct {
		name  string
		by    policytest.Sender
		event nostr.Event
		want  string
	}{
		{"a class no entry maps, a hundred times", alice, note(strings.Repeat("glimmet ", 100) + "call 1234 5678"),
			"reject " + refusedContact},
		{"a reserved name in a listing, a hundred times", alice,
			listing("desk-1", "desk", strings.Repeat("support ", 100)+"call 1234 5678"), "reject " + refusedContact},
		{"a reserved name an operator may use, a hundred times", operator,
			metadata(`{"name": "` + strings.Repeat("support ", 100) + `", "about": "call 1234 5678"}`), atAbout},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := chainOf(t, new(inbox).open, rule(standard))
			if got := answer(decide(c, &policytest.Facts{}, seeded(t, test.by.Input(test.event, noon)))); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

// short is the standard rule under a screen that reads 40 characters of a field and gives two findings, as an entry of
// a profile, and the list files it reads.
func short() (entry string, lists map[string]string) {
	lists = files()
	lists["lists/short.json"] = strings.Replace(screen, `"lists": {`,
		`"limits": {"maxLength": 40, "maxFindings": 2}, "lists": {`, 1)
	return rule(strings.Replace(standard, "@lists/screen.json", "@lists/short.json", 1)), lists
}

// TestAnEventTheScreenDidntReadWholeIsHeld: under a screen that reads 40 characters of a field and gives two findings,
// an event it didn't read whole, a field longer than that or more findings the rule acts on than that, is held for
// review, since what the screen left out may be anything; flagged or held words it read don't change why, and it
// opens no draft. Findings the rule passes over don't count. What the screen did read still refuses the event. One a
// moderator approved is accepted, and opens no draft.
func TestAnEventTheScreenDidntReadWholeIsHeld(t *testing.T) {
	const heldUnscreened = "hold restricted: held for review [hold.content.unscreened]"
	entry, lists := short()
	tests := []struct {
		name, text, want string
		drafts           int
	}{
		{"forty characters, nothing found", strings.Repeat("a lamp, ", 5), "accept", 0},
		{"forty-one", strings.Repeat("a lamp, ", 5) + "!", heldUnscreened, 0},
		{"two flagged words, and no more", "a quibbet and a quibbet", "accept", 1},
		{"three", "a quibbet, a quibbet, a quibbet", heldUnscreened, 0},
		{"a held word, then more than forty characters", "a zorblat " + strings.Repeat("and lamps ", 4),
			heldUnscreened, 0},
		{"words it passes over, then a flagged word", "glimmet glimmet glimmet quibbet", "accept", 1},
		{"contact details, then more than forty characters", "call 1234 5678 " + strings.Repeat("lamps ", 5),
			"reject " + refusedContact, 0},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var box inbox
			c, err := build(lists, box.open, entry)
			if err != nil {
				t.Fatalf("building the profile: %v", err)
			}
			if got := answer(decide(c, &policytest.Facts{}, seeded(t, alice.Input(note(test.text), noon)))); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
			if len(box.drafts) != test.drafts {
				t.Errorf("got drafts %+v, want %d", box.drafts, test.drafts)
			}
		})
	}

	var box inbox
	c, err := build(lists, box.open, entry)
	if err != nil {
		t.Fatalf("building the profile: %v", err)
	}
	approved := alice.Input(note("a quibbet, a quibbet, a quibbet"), noon)
	f := &policytest.Facts{Holds: map[string]policytest.Held{approved.Event.ID: {Input: approved,
		Reasons: []nostr.Reason{policy.HoldFor("content.unscreened").Reason}, Approved: true}}}
	if got := answer(decide(c, f, seeded(t, approved))); got != "accept" {
		t.Errorf("the approved event: got %q, want it accepted", got)
	}
	if len(box.drafts) != 0 {
		t.Errorf("the approved event opened drafts %+v", box.drafts)
	}
}
