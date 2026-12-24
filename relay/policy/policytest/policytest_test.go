package policytest_test

import (
	"slices"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
)

var now = time.Date(2026, 12, 24, 9, 30, 0, 0, time.UTC)

// note is an event a test sends.
var note = nostr.Event{CreatedAt: now.Unix(), Kind: 1, Tags: [][]string{{"t", "news"}}, Content: "hello"}

func TestSenderInput(t *testing.T) {
	alice, bob := policytest.NewSender("alice"), policytest.NewSender("bob")
	in := alice.Input(note, now)
	if err := in.Event.Verify(); err != nil {
		t.Errorf("the event doesn't verify: %v", err)
	}
	if in.Event.PubKey != nostrtest.NewSigner("alice").PublicKey() {
		t.Errorf("signed by %s, not alice's key", in.Event.PubKey)
	}
	if in.Event.Kind != note.Kind || in.Event.CreatedAt != note.CreatedAt || in.Event.Content != note.Content ||
		!slices.EqualFunc(in.Event.Tags, note.Tags, slices.Equal) {
		t.Errorf("event %+v, want the note %+v signed", in.Event, note)
	}
	parsed, err := nostr.ParseEvent(in.Raw)
	if err != nil || parsed.ID != in.Event.ID || parsed.Sig != in.Event.Sig {
		t.Errorf("raw %s reads back as %+v (%v), not the event", in.Raw, parsed, err)
	}
	if !in.Received.Equal(now) || !in.Now.Equal(now) {
		t.Errorf("received %v and decided %v, want both %v", in.Received, in.Now, now)
	}
	if in.Source.Type != policy.SourceIPv4 || in.Source.Network == "" {
		t.Errorf("source %+v, want a client over IPv4 on a network", in.Source)
	}
	if again := alice.Input(note, now); again.Event.ID != in.Event.ID || again.Event.Sig != in.Event.Sig ||
		string(again.Raw) != string(in.Raw) || again.Source != in.Source {
		t.Errorf("alice's note twice differs: %+v and %+v", in, again)
	}
	if other := bob.Input(note, now); other.Event.PubKey == in.Event.PubKey || other.Source == in.Source {
		t.Errorf("bob sends as alice: %+v", other.Source)
	}
}

func TestFactsKnowNothingAtFirst(t *testing.T) {
	var f policy.FactsWriter = &policytest.Facts{}
	key := nostrtest.NewSigner("alice").PublicKey()
	if _, seen := f.FirstSeen(key); seen {
		t.Error("a key seen")
	}
	if live := f.Live(key, "phones"); live != 0 {
		t.Errorf("%d live", live)
	}
	if _, kept := f.Address(nostr.Address{Kind: 30402, PubKey: key, Identifier: "a"}); kept {
		t.Error("an address kept")
	}
	if _, held := f.Held(note.ComputeID()); held {
		t.Error("an event held")
	}
	if list := f.Bans(); list == nil || len(list.Entries()) != 0 {
		t.Errorf("ban list %v, want an empty one", list)
	}
}

func TestFactsRecordWrites(t *testing.T) {
	alice := policytest.NewSender("alice")
	first, later := alice.Input(note, now), alice.Input(note, now.Add(time.Hour))
	f := &policytest.Facts{}
	f.Accept(first)
	f.Accept(later)
	if at, seen := f.FirstSeen(alice.Signer.PublicKey()); !seen || !at.Equal(now) {
		t.Errorf("first seen %v (%v), want %v", at, seen, now)
	}
	if len(f.Accepted) != 2 || !f.Accepted[0].Now.Equal(now) || !f.Accepted[1].Now.Equal(later.Now) {
		t.Errorf("accepted %+v, want both in order", f.Accepted)
	}

	bob := policytest.NewSender("bob")
	held := bob.Input(note, now.Add(2*time.Hour))
	reasons := []nostr.Reason{policy.HoldFor("new-key").Reason, policy.HoldFor("price").Reason}
	f.Hold(held, reasons)
	f.Hold(held, []nostr.Reason{policy.HoldFor("other").Reason})
	if got, found := f.Held(held.Event.ID); !found || got != reasons[0] {
		t.Errorf("held with %v (%v), want the first hold's reason %v", got, found, reasons[0])
	}
	if kept := f.Holds[held.Event.ID]; string(kept.Input.Raw) != string(held.Raw) || !slices.Equal(kept.Reasons,
		reasons) {
		t.Errorf("kept %+v, want the event's bytes and every reason of its first hold", kept)
	}
	if at, seen := f.FirstSeen(bob.Signer.PublicKey()); !seen || !at.Equal(held.Now) {
		t.Errorf("a hold's key first seen %v (%v), want %v", at, seen, held.Now)
	}
}

func TestFactsLive(t *testing.T) {
	key, other := nostrtest.NewSigner("alice").PublicKey(), nostrtest.NewSigner("bob").PublicKey()
	at := func(identifier string) nostr.Address {
		return nostr.Address{Kind: 30402, PubKey: key, Identifier: identifier}
	}
	clock := now
	f := &policytest.Facts{Now: func() time.Time { return clock }}
	f.SetAddress(at("live"), policy.AddressFacts{Category: "phones", Expires: now.Add(time.Hour)})
	f.SetAddress(at("forever"), policy.AddressFacts{Category: "phones"})
	f.SetAddress(at("freed"), policy.AddressFacts{Category: "phones", Expires: now.Add(time.Hour), Freed: true})
	f.SetAddress(at("lapsed"), policy.AddressFacts{Category: "phones", Expires: now})
	f.SetAddress(at("car"), policy.AddressFacts{Category: "cars", Expires: now.Add(time.Hour)})
	f.SetAddress(at("none"), policy.AddressFacts{})
	f.SetAddress(nostr.Address{Kind: 30402, PubKey: other, Identifier: "live"}, policy.AddressFacts{
		Category: "phones", Expires: now.Add(time.Hour)})
	tests := []struct {
		name          string
		advance       time.Duration
		key, category string
		want          int
	}{
		{"neither freed nor lapsed", 0, key, "phones", 2},
		{"in another category", 0, key, "cars", 1},
		{"another key's", 0, other, "phones", 1},
		{"no category", 0, key, "", 0},
		{"lapsed at its expiry", time.Hour, key, "phones", 1},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			clock = now.Add(test.advance)
			if got := f.Live(test.key, test.category); got != test.want {
				t.Errorf("%d live, want %d", got, test.want)
			}
		})
	}
	f.SetAddress(at("live"), policy.AddressFacts{Category: "phones", Freed: true})
	clock = now
	if got, kept := f.Address(at("live")); !kept || !got.Freed {
		t.Errorf("address %+v (%v), want the later facts in place of the earlier", got, kept)
	}
	if got := f.Live(key, "phones"); got != 1 {
		t.Errorf("%d live after a slot is freed, want 1", got)
	}
}

// newKeys is a rule that holds the events of a key the relay hasn't taken an event by before.
type newKeys struct{}

func (newKeys) ID() string {
	return "hold"
}

func (newKeys) Check(in policy.Input, f policy.Facts) (policy.Verdict, bool) {
	if _, seen := f.FirstSeen(in.Event.PubKey); seen {
		return policy.Verdict{}, false
	}
	return policy.HoldFor("new-key"), true
}

func TestFactsThroughAChain(t *testing.T) {
	c, err := chain.New([]policy.Rule{newKeys{}}, chain.Options{})
	if err != nil {
		t.Fatal(err)
	}
	alice := policytest.NewSender("alice")
	f := &policytest.Facts{}
	var got []policy.Action
	for minute := range 2 {
		in := alice.Input(nostr.Event{CreatedAt: now.Unix() + int64(minute), Kind: 1, Content: "hello"},
			now.Add(time.Duration(minute)*time.Minute))
		d := c.Decide(in, f)
		c.Commit(in, d, f)
		got = append(got, d.Action)
	}
	if want := []policy.Action{policy.Hold, policy.Accept}; !slices.Equal(got, want) {
		t.Errorf("decided %v, want %v: the first event's hold teaches the store its key", got, want)
	}
	if len(f.Holds) != 1 || len(f.Accepted) != 1 {
		t.Errorf("%d held and %d accepted, want one each", len(f.Holds), len(f.Accepted))
	}
}

func TestFactsHoldTheNewestVersionOfAnAddress(t *testing.T) {
	bob := policytest.NewSender("bob")
	version := func(minutes int, text string) policy.Input {
		event := nostr.Event{CreatedAt: now.Unix() + int64(minutes)*60, Kind: 30402, Tags: [][]string{{"d", "bike"}},
			Content: text}
		return bob.Input(event, now.Add(time.Duration(minutes)*time.Minute))
	}
	first, second, older := version(1, "first"), version(5, "second"), version(3, "older")
	f := &policytest.Facts{}
	for _, in := range []policy.Input{first, second, older} {
		f.Hold(in, []nostr.Reason{policy.HoldFor("new-key").Reason})
	}
	for _, test := range []struct {
		name string
		in   policy.Input
		want bool
	}{
		{"the first version, which a newer one replaced", first, false},
		{"the newest version", second, true},
		{"an older version held after it", older, false},
	} {
		if _, held := f.Held(test.in.Event.ID); held != test.want {
			t.Errorf("%s: held %v, want %v", test.name, held, test.want)
		}
	}
	if len(f.Holds) != 1 {
		t.Errorf("%d held, want the newest version alone", len(f.Holds))
	}
}

func TestFactsHeldEventsLapseAtTheirExpiry(t *testing.T) {
	bob := policytest.NewSender("bob")
	expires := now.Add(24 * time.Hour)
	version := func(minutes int, lapses time.Time) policy.Input {
		event := nostr.Event{CreatedAt: now.Unix() + int64(minutes)*60, Kind: 30402, Tags: [][]string{{"d", "bike"},
			{"expiration", strconv.FormatInt(lapses.Unix(), 10)}}, Content: "bike"}
		return bob.Input(event, now.Add(time.Duration(minutes)*time.Minute))
	}
	lapsing, older := version(5, expires), version(1, expires.Add(24*time.Hour))
	clock := now
	f := &policytest.Facts{Now: func() time.Time { return clock }}
	reasons := []nostr.Reason{policy.HoldFor("new-key").Reason}
	f.Hold(lapsing, reasons)
	for _, test := range []struct {
		name string
		at   time.Time
		want bool
	}{
		{"a nanosecond before its expiry", expires.Add(-time.Nanosecond), true},
		{"at its expiry", expires, false},
	} {
		clock = test.at
		if _, held := f.Held(lapsing.Event.ID); held != test.want {
			t.Errorf("%s: held %v, want %v", test.name, held, test.want)
		}
	}
	f.Hold(older, reasons)
	if _, held := f.Held(older.Event.ID); !held {
		t.Error("an older version isn't held once the newer one lapsed")
	}
}
