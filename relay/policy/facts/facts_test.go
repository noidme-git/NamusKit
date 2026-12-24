package facts_test

import (
	"fmt"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/facts"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// start is when the morning the tests play out begins.
var start = time.Date(2026, 12, 24, 9, 30, 0, 0, time.UTC)

// The people who send the relay events.
var (
	alice = policytest.NewSender("alice")
	bob   = policytest.NewSender("bob")
	carol = policytest.NewSender("carol")
)

// heldReasons are the reasons a chain holds bob's bike with: every hold's, in the chain's order.
var heldReasons = []nostr.Reason{policy.HoldFor("new-key").Reason, policy.HoldFor("price").Reason}

// note is a text note made minutes after start.
func note(minutes int) nostr.Event {
	return nostr.Event{CreatedAt: start.Unix() + int64(minutes)*60, Kind: 1, Tags: [][]string{}, Content: "hello"}
}

// listing is a listing at d, an addressable event, made minutes after start.
func listing(d string, minutes int) nostr.Event {
	return nostr.Event{CreatedAt: start.Unix() + int64(minutes)*60, Kind: 30402, Tags: [][]string{{"d", d}},
		Content: "for sale"}
}

// desk is carol's listing, which a write the tests tear holds.
var desk = listing("desk", 200)

// addressOf is the address of sender's listing at d.
func addressOf(sender policytest.Sender, d string) nostr.Address {
	return nostr.Address{Kind: 30402, PubKey: sender.Signer.PublicKey(), Identifier: d}
}

// idOf is the ID of event as sender signs it.
func idOf(sender policytest.Sender, event nostr.Event) string {
	return sender.Input(event, start).Event.ID
}

// options are a store's options in dir, on clock.
func options(dir string, clock *testkit.ManualClock) facts.Options {
	return facts.Options{Dir: dir, Now: clock.Now}
}

// open opens the store o gives, failing the test when it can't, and closes it as the test ends.
func open(t *testing.T, o facts.Options) *facts.Store {
	t.Helper()
	store, err := facts.Open(o)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	t.Cleanup(func() { store.Close() })
	return store
}

// commitMorning makes, through w, the writes a relay's chain and rules make over the morning: alice's notes accepted,
// her listings counted in their categories, and bob's first listing held, then held again with other reasons.
func commitMorning(w policy.FactsWriter) {
	w.Accept(alice.Input(note(0), start))
	w.Hold(bob.Input(listing("bike", 1), start.Add(time.Minute+250*time.Microsecond)), heldReasons)
	w.SetAddress(addressOf(alice, "phone"), policy.AddressFacts{Category: "phones", Published: start,
		Expires: start.Add(48 * time.Hour)})
	w.SetAddress(addressOf(alice, "car"), policy.AddressFacts{Category: "cars", Published: start.Add(time.Minute),
		Expires: start.Add(6 * time.Hour)})
	w.SetAddress(addressOf(alice, "sold"), policy.AddressFacts{Category: "phones", Published: start, Freed: true})
	w.SetAddress(addressOf(alice, "lamp"), policy.AddressFacts{Category: "homes", Published: start})
	w.SetAddress(addressOf(alice, "lamp"), policy.AddressFacts{Category: "homes", Published: start,
		Expires: start.Add(3*time.Hour + 500*time.Millisecond)})
	w.Accept(alice.Input(note(120), start.Add(2*time.Hour+time.Nanosecond)))
	w.Hold(bob.Input(listing("bike", 1), start.Add(3*time.Hour)), []nostr.Reason{policy.HoldFor("other").Reason})
}

// answers are what f answers about the morning's people, addresses and events, a line each.
func answers(f policy.Facts) []string {
	var lines []string
	for _, sender := range []struct {
		name string
		policytest.Sender
	}{{"alice", alice}, {"bob", bob}, {"carol", carol}} {
		at, seen := f.FirstSeen(sender.Signer.PublicKey())
		lines = append(lines, fmt.Sprintf("%s first seen %v: %v", sender.name, at, seen))
		for _, category := range []string{"phones", "cars", "homes", ""} {
			lines = append(lines, fmt.Sprintf("%s live in %q: %d", sender.name, category,
				f.Live(sender.Signer.PublicKey(), category)))
		}
		for _, d := range []string{"phone", "car", "sold", "lamp", "bike", "none"} {
			kept, found := f.Address(addressOf(sender.Sender, d))
			lines = append(lines, fmt.Sprintf("%s's %s: %+v %v", sender.name, d, kept, found))
		}
	}
	for _, event := range []struct {
		name string
		id   string
	}{{"bob's bike", idOf(bob, listing("bike", 1))}, {"alice's note", idOf(alice, note(0))},
		{"carol's desk", idOf(carol, desk)}} {
		if reason, held := f.Held(event.id); held {
			lines = append(lines, fmt.Sprintf("%s held: %q", event.name, reason.String()))
		} else {
			lines = append(lines, event.name+" not held")
		}
	}
	return append(lines, fmt.Sprintf("%d bans", len(f.Bans().Entries())))
}

// noon is when the tests ask the store about the morning, before any address of it lapses.
var noon = start.Add(150 * time.Minute)

func TestTheStoreAnswersAsTheContractSays(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	store := open(t, options(t.TempDir(), clock))
	commitMorning(store)
	fake := &policytest.Facts{Now: clock.Now}
	commitMorning(fake)
	want := answers(fake)
	if got := answers(store); !slices.Equal(got, want) {
		t.Errorf("the store answers\n%s\nthe contract's fake answers\n%s", lines(got), lines(want))
	}
	for _, line := range []string{
		"alice first seen 2026-12-24 09:30:00 +0000 UTC: true",
		"bob first seen 2026-12-24 09:31:00.00025 +0000 UTC: true",
		"carol first seen 0001-01-01 00:00:00 +0000 UTC: false",
		`alice live in "phones": 1`,
		`alice live in "cars": 1`,
		`alice live in "homes": 1`,
		`bob's bike held: "restricted: held for review [hold.new-key]"`,
		"alice's note not held",
	} {
		if !slices.Contains(want, line) {
			t.Errorf("the morning doesn't give %q", line)
		}
	}
}

func TestReplayAfterARestartGivesTheSameAnswers(t *testing.T) {
	clock := testkit.NewManualClock(noon)
	o := options(t.TempDir(), clock)
	store := open(t, o)
	commitMorning(store)
	want := answers(store)
	if err := store.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	if got := answers(open(t, o)); !slices.Equal(got, want) {
		t.Errorf("after a restart the store answers\n%s\nbefore it\n%s", lines(got), lines(want))
	}
}

// lines is answers as a block of text, a line each.
func lines(answers []string) string {
	text := ""
	for _, line := range answers {
		text += "  " + line + "\n"
	}
	return text
}
