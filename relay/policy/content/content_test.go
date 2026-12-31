package content_test

import (
	"strings"
	"testing"
	"testing/fstest"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/content"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The tests drive the package through its one seam, as a relay does: a profile names the rule, Register makes it,
// profile.Build makes the chain, the chain decides, and a flag's drafts come out of the func Register was given.

// profileFile is the profile's path in the test's file system; list files sit beside it.
const profileFile = "relay/profile.json"

// noon is when the tests' events are made and decided.
var noon = time.Date(2026, 12, 25, 12, 0, 0, 0, time.UTC)

// The senders: alice and bob write events, and the operator's key is the one the operators' list holds.
var (
	alice    = policytest.NewSender("alice")
	bob      = policytest.NewSender("bob")
	operator = policytest.NewSender("operator")
)

// screen is the text screen the tests' rules read, with made-up words and example hosts only: contact details,
// numbers in digits or in words and email addresses, as "contact"; links to hosts other than example.org, as "link";
// two reserved names; and made-up words of four classes of their own, one of which no rule maps.
const screen = `{"v": 1, "detectors": [
  {"id": "number", "type": "digits", "class": "contact", "numberWords": ["numbers.en"]},
  {"id": "mail", "type": "email", "class": "contact", "spelledForms": ["ats.en"]},
  {"id": "link", "type": "links", "class": "link", "schemes": ["http", "https"], "tlds": ["tlds"],
    "allowedHosts": ["example.org"]},
  {"id": "reserved", "type": "reservedNames", "class": "reserved-name", "lists": ["reserved.en"]},
  {"id": "words", "type": "words", "class": "listed", "lists": ["words.en"]}],
 "lists": {
  "numbers.en": [{"text": "zero", "value": 0}, {"text": "one", "value": 1}, {"text": "two", "value": 2},
    {"text": "three", "value": 3}, {"text": "four", "value": 4}, {"text": "five", "value": 5},
    {"text": "six", "value": 6}, {"text": "seven", "value": 7}, {"text": "eight", "value": 8},
    {"text": "nine", "value": 9}],
  "ats.en": ["at"],
  "tlds": ["com", "net", "org", "test"],
  "reserved.en": ["support", "help desk"],
  "words.en": ["zorblat", {"text": "quibbet", "class": "watched"}, {"text": "snorf", "class": "hushed"},
    {"text": "glimmet", "class": "unmapped"}]}}`

// files are the list files beside the tests' profiles: the screen, and the operators' keys.
func files() map[string]string {
	return map[string]string{
		"lists/screen.json": screen,
		"lists/operators":   "# the relay's operators\n" + operator.Signer.PublicKey() + "\n",
	}
}

// standard are the options of the rule most tests run: it reads notes' content (kind 1); listings' content, title and
// summary, joined (kind 30402); and profiles' names and about (kind 0). It refuses contact details and links, and a
// reserved name in a profile's names unless an operator's key wrote it; holds the listed words; flags the watched
// ones; and refuses the hushed ones in silence.
const standard = `{
  "screen": "@lists/screen.json",
  "fields": [
    {"kinds": [1], "content": true},
    {"kinds": [30402], "content": true, "tags": ["title", "summary"], "join": true},
    {"kinds": [0], "metadata": ["name", "display_name", "about"]}
  ],
  "on": [
    {"classes": ["contact"], "action": "reject", "words": "contact details aren't allowed"},
    {"classes": ["link"], "action": "reject"},
    {"classes": ["reserved-name"], "action": "reject", "words": "this name is kept for the relay's operators",
      "fields": ["name", "display_name"], "exempt": "@lists/operators"},
    {"classes": ["listed"], "action": "hold"},
    {"classes": ["watched"], "action": "flag", "clock": "standard"},
    {"classes": ["hushed"], "action": "shadow"}
  ]}`

// The answers the standard rule gives.
const (
	refusedContact  = "invalid: contact details aren't allowed [content.contact@content]"
	refusedLink     = "invalid: this text isn't allowed [content.link@content]"
	refusedReserved = "invalid: this name is kept for the relay's operators [content.reserved-name@name]"
	heldListed      = "restricted: held for review [hold.content.listed]"
	hushed          = "invalid: this text isn't allowed [content.hushed@content]"
	refusedMetadata = "invalid: this text isn't allowed [content.metadata@content]"
)

// rule is a profile's entry for a content rule with options.
func rule(options string) string {
	return `{"rule":"content","options":` + options + `}`
}

// build builds the profile that runs rules, each an entry as rule gives it, with rule references on, a set, "words",
// which no screen can be, and files beside it, by their names in the profile's folder, and with Register given open
// for drafts.
func build(files map[string]string, open func(contract.TicketDraft), rules ...string) (*chain.Chain, error) {
	document := `{"v":1,"reasons":{"ruleRefs":true},"sets":{"words":["zorblat"]},"rules":[` + strings.Join(rules, ",") +
		`]}`
	fsys := fstest.MapFS{profileFile: {Data: []byte(document)}}
	for name, data := range files {
		fsys["relay/"+name] = &fstest.MapFile{Data: []byte(data)}
	}
	p, err := profile.Load(fsys, profileFile)
	if err != nil {
		return nil, err
	}
	var r profile.Registry
	content.Register(&r, open)
	return profile.Build(p, profile.Deps{Rules: &r})
}

// chainOf is build's chain, failing the test when it doesn't build.
func chainOf(t *testing.T, open func(contract.TicketDraft), rules ...string) *chain.Chain {
	t.Helper()
	c, err := build(files(), open, rules...)
	if err != nil {
		t.Fatalf("building the profile: %v", err)
	}
	return c
}

// inbox keeps the drafts a rule opens, in order.
type inbox struct {
	drafts []contract.TicketDraft
}

// open keeps draft.
func (b *inbox) open(draft contract.TicketDraft) {
	b.drafts = append(b.drafts, draft)
}

// decide is the chain's decision about in, which the chain then records in f, as a relay's plugin does.
func decide(c *chain.Chain, f *policytest.Facts, in policy.Input) chain.Decision {
	d := c.Decide(in, f)
	c.Commit(in, d, f)
	return d
}

// seeded is in, once the seeds of FuzzDecide hold its event: every unit test here decides its events through it.
func seeded(t *testing.T, in policy.Input) policy.Input {
	t.Helper()
	testkit.CheckSeeds(t, "FuzzDecide", in.Raw)
	return in
}

// answer is a decision as a relay's log reads it: its action, and its reason unless it accepts.
func answer(d chain.Decision) string {
	if d.Action == policy.Accept {
		return string(d.Action)
	}
	return string(d.Action) + " " + d.Verdict.String()
}

// note is a note (kind 1) with text as its content.
func note(text string) nostr.Event {
	return nostr.Event{CreatedAt: noon.Unix(), Kind: 1, Tags: [][]string{}, Content: text}
}

// listing is a listing (kind 30402) at the d identifier, with title and text as its description, and tags after them.
func listing(identifier, title, text string, tags ...[]string) nostr.Event {
	all := append([][]string{{"d", identifier}, {"title", title}}, tags...)
	return nostr.Event{CreatedAt: noon.Unix(), Kind: 30402, Tags: all, Content: text}
}

// metadata is a profile (kind 0) with its metadata, as JSON, as its content.
func metadata(document string) nostr.Event {
	return nostr.Event{CreatedAt: noon.Unix(), Kind: 0, Tags: [][]string{}, Content: document}
}

// TestTheActionTable: what the rule does with each class its options name, through the chain, as its sender and the
// relay's counts read it: reject refuses in the entry's words, or the rule's own, with the class and the field; shadow
// refuses in silence, giving the relay's counts the reason; hold keeps the event for review, naming the class alone;
// flag accepts the event and, once the chain has, opens one draft; and a class the options don't map, or a finding in
// a field its entry doesn't read, does nothing.
func TestTheActionTable(t *testing.T) {
	tests := []struct {
		name   string
		event  nostr.Event
		want   string
		drafts int
	}{
		{"reject, in the entry's words", note("call me on 1234 5678 after six"), "reject " + refusedContact, 0},
		{"reject, in the rule's own words", note("see https://example.com/zorb"), "reject " + refusedLink, 0},
		{"shadow", note("a snorf, gently used"), "shadowReject " + hushed, 0},
		{"hold", note("a zorblat for sale"), "hold " + heldListed, 0},
		{"flag", note("a quibbet for sale"), "accept", 1},
		{"a class no entry maps: nothing", note("a glimmet for sale"), "accept", 0},
		{"a finding outside its entry's fields: nothing", note("the help desk is open"), "accept", 0},
		{"nothing found", note("a lamp, barely used"), "accept", 0},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var box inbox
			c := chainOf(t, box.open, rule(standard))
			if got := answer(decide(c, &policytest.Facts{}, seeded(t, alice.Input(test.event, noon)))); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
			if len(box.drafts) != test.drafts {
				t.Errorf("got %d drafts, want %d", len(box.drafts), test.drafts)
			}
		})
	}
}

// TestTheFirstRefusalWins: the screen's findings come in the order they start, and the first whose class refuses,
// outright or in silence, decides, wherever a hold or a flag comes; the rules after it don't run.
func TestTheFirstRefusalWins(t *testing.T) {
	tests := []struct {
		name string
		text string
		want string
	}{
		{"a link, then a number", "see https://example.com or call 1234 5678", "reject " + refusedLink},
		{"a number, then a link", "call 1234 5678 or see https://example.com", "reject " + refusedContact},
		{"a hushed word, then a number", "a snorf, call 1234 5678", "shadowReject " + hushed},
		{"a held word, then a number", "a zorblat, call 1234 5678", "reject " + refusedContact},
		{"a flagged word, then a link", "a quibbet at https://example.com", "reject " + refusedLink},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var box inbox
			c := chainOf(t, box.open, rule(standard))
			if got := answer(decide(c, &policytest.Facts{}, seeded(t, alice.Input(note(test.text), noon)))); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
			if len(box.drafts) != 0 {
				t.Errorf("a refused event opened %d drafts", len(box.drafts))
			}
		})
	}
}

// TestHoldsCollect: a held event that one content rule holds and another holds too is held with both reasons, in the
// chain's order, the first rule's the answer; one rule that finds two classes it holds names the first it finds.
func TestHoldsCollect(t *testing.T) {
	holdsWatched := strings.Replace(standard, `"action": "flag", "clock": "standard"`, `"action": "hold"`, 1)
	second := `{"id": "titles", "screen": "@lists/screen.json", "fields": [{"kinds": [1], "content": true}],
	  "on": [{"classes": ["watched"], "action": "hold"}]}`
	c := chainOf(t, nil, rule(holdsWatched), rule(second))
	d := decide(c, &policytest.Facts{}, seeded(t, alice.Input(note("a zorblat and a quibbet"), noon)))
	want := []string{heldListed, "restricted: held for review [hold.titles.watched]"}
	if d.Action != policy.Hold || len(d.Holds) != len(want) {
		t.Fatalf("got %s with holds %v, want a hold with %q", d.Action, d.Holds, want)
	}
	for index, reason := range d.Holds {
		if reason.String() != want[index] {
			t.Errorf("hold %d: got %q, want %q", index, reason, want[index])
		}
	}
}

// TestNoAnswerRepeatsTheEventsText: whatever a text holds, the rule's answer is its configured words and its rule
// alone, never the text it found nor the field's: here each refusal and hold carries none of the text that matched,
// and is exactly the answer its entry gives.
func TestNoAnswerRepeatsTheEventsText(t *testing.T) {
	tests := []struct {
		text, matched, want string
	}{
		{"reach me: 9876 5432, any time", "9876 5432", "reject " + refusedContact},
		{"nine eight seven six five four three two", "nine eight seven six", "reject " + refusedContact},
		{"mail zorb.flim@example.com today", "zorb.flim@example.com", "reject " + refusedContact},
		{"write to flim at example.net", "flim at example.net", "reject " + refusedContact},
		{"visit shop.example.net now", "shop.example.net", "reject " + refusedLink},
		{"a ZORBLAT, as new", "ZORBLAT", "hold " + heldListed},
		{"snorf snorf", "snorf", "shadowReject " + hushed},
	}
	for _, test := range tests {
		var box inbox
		c := chainOf(t, box.open, rule(standard))
		got := answer(decide(c, &policytest.Facts{}, seeded(t, alice.Input(note(test.text), noon))))
		if got != test.want {
			t.Errorf("%q: got %q, want %q", test.text, got, test.want)
		}
		if strings.Contains(got, test.matched) || strings.Contains(got, test.text) {
			t.Errorf("%q: the answer %q repeats the event's text", test.text, got)
		}
	}
}
