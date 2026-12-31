package main

import (
	"encoding/json"
	"os"
	"reflect"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// FuzzProfile loads any profile, with the keys testkit.PlantKeys plants in it, beside the unit tests' catalogue, as
// the relay loads its own, and holds load to its doc: a refusal within strict's bounds that repeats no key
// (testkit.CheckRefusal), the same each time, and no profile with it, nor without one; and a profile it takes holds no
// key and is one the relay serves by (checkServes). Its seeds hold the kit's template of a marketplace's search
// profile and every profile a unit test loads.
func FuzzProfile(f *testing.F) {
	template, err := os.ReadFile(listingsTemplate)
	if err != nil {
		f.Fatal(err)
	}
	own, err := os.ReadFile("testdata/search.json")
	if err != nil {
		f.Fatal(err)
	}
	testkit.CheckSeeds(f, f.Name(), template, own)
	f.Fuzz(func(t *testing.T, given []byte) {
		planted, clock := testkit.PlantKeys(given), testkit.NewManualClock(start)
		p, err := newTestOpener(testFiles(t), clock).load(planted)
		testkit.CheckRefusal(t, err)
		if _, again := newTestOpener(testFiles(t), clock).load(planted); !reflect.DeepEqual(err, again) {
			t.Errorf("refused with %v, then with %v", err, again)
		}
		if (err == nil) != (p != nil) {
			t.Errorf("loaded %v, refused %v", p, err)
		}
		if err != nil {
			return
		}
		if testkit.ReadJSON(planted).HoldsKey() {
			t.Error("loaded a profile with a key written in it")
		}
		checkServes(t, p, clock.Now)
	})
}

// checkServes checks what the relay takes for granted of a profile it loaded: the longest message, the most filters of
// a request and the most events of a filter are bounds, and nothing paces a write; every kind it searches has an
// address; its index opens; a client reads each refusal, in the profile's words, as the relay means it; and its
// information document publishes the bounds a client keeps to.
func checkServes(t *testing.T, p *profile, now func() time.Time) {
	t.Helper()
	limits := p.limits
	if p.maxMessage <= 0 || limits.FiltersPerRequest <= 0 || limits.MaxLimit <= 0 {
		t.Errorf("took a message of %d bytes, %d filters a request and %d events a filter as bounds", p.maxMessage,
			limits.FiltersPerRequest, limits.MaxLimit)
	}
	writes := []budget.Rate{limits.Wraps.PerLogin, limits.Wraps.PerDevice, limits.Reports.PerLogin,
		limits.Reports.PerDevice, limits.NewKeysPerNetwork, limits.NewKeysPerSite, limits.NewKeysPerDevice}
	if len(limits.Wraps.Kinds)+len(limits.Reports.Kinds) > 0 ||
		slices.ContainsFunc(writes, func(paced budget.Rate) bool { return paced != budget.Rate{} }) {
		t.Errorf("took a budget for writes: %+v", limits)
	}
	for _, kind := range p.kinds {
		if kind.Class() != nostr.Addressable {
			t.Errorf("searches kind %d, whose events have no address", kind)
		}
	}
	if _, err := p.newIndex(now); err != nil {
		t.Errorf("its index doesn't open: %v", err)
	}
	var given []nostr.Reason
	for _, r := range everyRefusal() {
		given = append(given, p.reasons.reason(r, ""), p.reasons.reason(r, "price"))
	}
	for _, r := range budgetRefusals() {
		given = append(given, p.reasons.budget(budget.Decision{Refusal: r}),
			p.reasons.budget(budget.Decision{Refusal: r, Retry: 10 * time.Second}))
	}
	for _, reason := range given {
		if read, err := nostr.ParseReason(reason.String()); err != nil || read != reason {
			t.Errorf("means %+v; a client reads %q as %+v, %v", reason, reason.String(), read, err)
		}
	}
	var document struct {
		Limitation struct {
			MaxMessageLength int64 `json:"max_message_length"`
			MaxLimit         int   `json:"max_limit"`
			RestrictedWrites bool  `json:"restricted_writes"`
		} `json:"limitation"`
	}
	err := json.Unmarshal(p.information, &document)
	if published := document.Limitation; err != nil || published.MaxMessageLength != p.maxMessage ||
		published.MaxLimit != limits.MaxLimit || !published.RestrictedWrites {
		t.Errorf("publishes %s, %v; want a message of %d bytes, %d events a filter and no writes", p.information, err,
			p.maxMessage, limits.MaxLimit)
	}
}

// ownRefusals are every text r refuses a client with, about no extension or about one a search takes, within a budget
// that paces nothing.
func ownRefusals(r reasons) map[string]bool {
	texts := map[string]bool{}
	for _, own := range everyRefusal() {
		for _, extension := range []string{"", "sort", "price", "spec", "near", "within", "include", "after"} {
			texts[r.reason(own, extension).String()] = true
		}
	}
	for _, own := range budgetRefusals() {
		texts[r.budget(budget.Decision{Refusal: own}).String()] = true
	}
	return texts
}

// FuzzAnswer gives the relay any message a client may send, and holds answer to its doc, by what
// nostr.ParseClientMessage reads of it: the relay never fails; a strict client reads each reply
// (nostr.ParseRelayMessage); a refusal is one of the relay's own texts (ownRefusals), whatever the message held; and
// the replies are those its doc gives such a message (checkReplies). Its seeds hold every message a unit test asks an
// answer to.
func FuzzAnswer(f *testing.F) {
	testkit.CheckSeeds(f, f.Name())
	f.Fuzz(func(t *testing.T, message []byte) {
		w := newWorld(t)
		g := w.store.generation()
		written, _, err := g.answer(message, w.spend)
		if err != nil {
			t.Fatalf("a fault in the relay: %v", err)
		}
		own := ownRefusals(g.profile.reasons)
		replies := make([]nostr.RelayMessage, len(written))
		for at, reply := range written {
			read, err := nostr.ParseRelayMessage(reply)
			if err != nil {
				t.Fatalf("no client reads the reply %s: %v", reply, err)
			}
			if read.Text != "" && !own[read.Text] {
				t.Errorf("the reply %s isn't in the relay's own words", reply)
			}
			replies[at] = read
		}
		checkReplies(t, w, message, written, replies)
	})
}

// checkReplies checks the replies to message, as they were written and as a client reads them: a request's are events
// the relay holds, each in its bytes and once, at most three for a filter, the test profile's maxLimit, and then its
// EOSE; a COUNT's is one count, of no more than the relay holds; an EVENT's is an OK that takes no event, by its ID; a
// CLOSE has none; a request or a COUNT the relay refuses has one CLOSED, of its own subscription; and any other
// message, one NOTICE.
func checkReplies(t *testing.T, w *world, message []byte, written [][]byte, replies []nostr.RelayMessage) {
	t.Helper()
	read, err := nostr.ParseClientMessage(message)
	last := nostr.RelayMessage{}
	if len(replies) > 0 {
		last = replies[len(replies)-1]
	}
	isClosed := len(replies) == 1 && last.Type == nostr.MessageClosed && last.Subscription == read.Subscription
	var isAnswer bool
	switch {
	case err != nil && read.Subscription != "":
		isAnswer = isClosed
	case err == nil && read.Type == nostr.MessageRequest:
		isAnswer = isClosed || last.Type == nostr.MessageEndOfStored && last.Subscription == read.Subscription &&
			len(replies)-1 <= 3*len(read.Filters) && areStored(w, read.Subscription, written[:len(written)-1])
	case err == nil && read.Type == nostr.MessageCount:
		var counted []any
		isAnswer = isClosed || len(replies) == 1 && json.Unmarshal(written[0], &counted) == nil && len(counted) == 3 &&
			counted[0] == "COUNT" && counted[1] == read.Subscription && isCountOf(counted[2], len(w.stored))
	case err == nil && read.Type == nostr.MessageEvent:
		isAnswer = len(replies) == 1 && last.Type == nostr.MessageOK && last.EventID == read.Event.ID && !last.Accepted
	case err == nil && read.Type == nostr.MessageClose:
		isAnswer = len(replies) == 0
	default:
		isAnswer = len(replies) == 1 && last.Type == nostr.MessageNotice
	}
	if !isAnswer {
		t.Errorf("answered %.200q, read as %+v, %v, with %q", message, read, err, written)
	}
}

// areStored reports whether each of events is an EVENT of subscription with an event w's relay holds, in the bytes it
// was stored in, no two the same.
func areStored(w *world, subscription string, events [][]byte) bool {
	left := map[string]bool{}
	for _, raw := range w.stored {
		if message, err := nostr.StoredEventMessage(subscription, raw); err == nil {
			left[string(message)] = true
		}
	}
	for _, event := range events {
		if !left[string(event)] {
			return false
		}
		delete(left, string(event))
	}
	return true
}

// isCountOf reports whether value, a COUNT's as encoding/json reads it, counts from none to most.
func isCountOf(value any, most int) bool {
	object, _ := value.(map[string]any)
	count, isNumber := object["count"].(float64)
	return len(object) == 1 && isNumber && count >= 0 && count <= float64(most)
}
