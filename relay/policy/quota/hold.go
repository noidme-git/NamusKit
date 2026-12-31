package quota

import (
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// HoldConfig configures a Hold. Its fields' JSON names are its options' in a profile.
type HoldConfig struct {
	// ID names the rule in its chain; "hold" when it's empty.
	ID string `json:"id"`
	// Kinds are the kinds of the events it may hold.
	Kinds []nostr.Kind `json:"kinds"`
	// When are what make it hold an event of its kinds.
	When HoldWhen `json:"when"`
	// Words are its refusal's words; each left empty is the rule's own.
	Words HoldWords `json:"words"`
}

// HoldWords are a Hold's refusal's words.
type HoldWords struct {
	// Rejected refuses an event a moderator rejected in review: "rejected in review".
	Rejected string `json:"rejected"`
}

// HoldWhen are what make a Hold hold an event of its kinds: each that's given holds the events it names. None holds
// the events of logins that weren't attested: a write policy never sees an attestation, so it's the gate's to
// require, and Register refuses a profile that names noAttest (AttestationAtGate).
type HoldWhen struct {
	// NewKey holds the events of a key while it's new; nil for none.
	NewKey *NewKeyHold `json:"newKey"`
	// Areas hold the events in some areas, each until it ends.
	Areas []AreaHold `json:"areas"`
}

// NewKeyHold holds the events of a key while it's new: for a time after the relay first takes an event by it, until
// the relay has accepted its first events, or both, whichever it gives.
type NewKeyHold struct {
	// YoungerThan holds the events of a key the relay first took an event by less than this long before, or never
	// (policy.Facts.FirstSeen), such as "7d".
	YoungerThan *config.Duration `json:"youngerThan"`
	// First holds a key's events until its chain has accepted this many of them, as it accepts one a moderator
	// approved. It counts only what its chain accepts while it's configured: turned on for a relay that took a key's
	// events before, it holds that key's next ones as well, until this many pass, and so does a relay that forgot the
	// count, a tally that never lapses, to keep its facts within their bound (policy.FactsWriter.SetTally). And it
	// counts an approved event as the relay imports it, through its write policy: a relay whose import skips the write
	// policy never counts one, and holds the key's events for good.
	First *int `json:"first"`
}

// AreaHold holds the events in one area until it ends, as a moderator holds them to answer a wave of spam in one
// place.
type AreaHold struct {
	// Cell is the area: a geohash cell, whose events are those with a g tag that names it or a cell inside it.
	Cell string `json:"cell"`
	// Until is when the hold ends, in RFC 3339, such as "2027-01-31T18:30:00Z": it holds no event from then on.
	Until *time.Time `json:"until"`
	// YoungerThan holds only the events of a key the relay first took an event by less than this long before, or
	// never; nil holds every key's.
	YoungerThan *config.Duration `json:"youngerThan"`
}

// What NewHold refuses a configuration with, beside NoKinds and BadAge, each at its option's path. None repeats a
// value.
const (
	// NoTriggers is a hold that holds nothing: no new key's hold and no area.
	NoTriggers strict.Problem = "no triggers: a hold holds the events of new keys, of areas, or both"
	// NoNewKeyTrigger is a new key's hold with neither an age nor a first.
	NoNewKeyTrigger strict.Problem = "no age and no first: a new key's hold says for how long, or how many events"
	// BadFirst is a new key's first below 1.
	BadFirst strict.Problem = "a first below 1"
	// NoCell is an area with no cell.
	NoCell strict.Problem = "no cell"
	// NoEnd is an area with no end.
	NoEnd strict.Problem = "no end: an area's hold says until when"
)

// Hold is the rule that holds the events of its kinds for review (policy.HoldFor): "new-key", while their key is new,
// as its configuration says, and "area", while an area's hold holds them. Its chain answers each hold in the profile's
// words for holds, as in "restricted: held for review [hold.new-key]", answers a held event sent again as it did
// first, before any rule runs, and lets an event a moderator approved pass every hold as the relay imports it
// (package chain).
//
// A moderator who rejects an event in review bans it by its ID with the why "<id>.rejected", the rule of the hold's
// refusal (an event entry, package bans), and the relay forgets it. So the hold refuses, blocked, "<id>.rejected", an
// event of its kinds that such an entry bans, before it looks at its triggers: a rejected event sent again is
// refused, as "blocked: rejected in review [hold.rejected]", never held for review again, however new its key. Every
// other ban, such as a takedown's of a live item's ID, is the bans rule's to answer (package access), in its words.
//
// As its chain accepts an event of its kinds, and only then, it counts it for its key, in a tally named
// "<id>:first:<key>", up to the first its new key's hold gives.
//
// A hold bounds nothing it holds: a Quota of the same kinds in its chain does, as it counts held events toward its
// caps, so a key and a network send no more for review a day than they could have had taken.
type Hold struct {
	id       string
	kinds    []nostr.Kind
	young    time.Duration // how long a key is new; zero for no age
	first    int           // how many of a key's events its chain accepts before they pass; zero for none
	areas    []area
	rejected string // the words that refuse an event a review rejected
}

// defaultRejectedWords are the words that refuse an event a review rejected, when a Hold's configuration gives none.
const defaultRejectedWords = "rejected in review"

// area is an AreaHold, as a Hold checks it.
type area struct {
	cell  string
	until time.Time
	young time.Duration // zero for every key
}

// NewHold makes the Hold c configures. It refuses, as a strict.Errors: no kinds (NoKinds, at $.kinds); nothing to
// hold for (NoTriggers, at $.when); a new key's hold with neither an age nor a first (NoNewKeyTrigger, at
// $.when.newKey), an age that isn't longer than no time (BadAge, at its path) or a first below 1 (BadFirst, at its
// path); and an area with no cell (NoCell), no end (NoEnd), or an age that isn't longer than no time (BadAge), each
// at its path.
func NewHold(c HoldConfig) (*Hold, error) {
	var refusals strict.Collector
	if len(c.Kinds) == 0 {
		refusals.Refuse("$.kinds", NoKinds)
	}
	if c.When.NewKey == nil && len(c.When.Areas) == 0 {
		refusals.Refuse("$.when", NoTriggers)
	}
	h := &Hold{id: or(c.ID, "hold"), kinds: slices.Clone(c.Kinds),
		rejected: or(c.Words.Rejected, defaultRejectedWords)}
	if n := c.When.NewKey; n != nil {
		if n.YoungerThan == nil && n.First == nil {
			refusals.Refuse("$.when.newKey", NoNewKeyTrigger)
		}
		h.young = age(n.YoungerThan, "$.when.newKey.youngerThan", &refusals)
		if n.First != nil {
			if h.first = *n.First; h.first < 1 {
				refusals.Refuse("$.when.newKey.first", BadFirst)
			}
		}
	}
	for index, given := range c.When.Areas {
		at := "$.when.areas[" + strconv.Itoa(index) + "]"
		if given.Cell == "" {
			refusals.Refuse(at+".cell", NoCell)
		}
		made := area{cell: given.Cell, young: age(given.YoungerThan, at+".youngerThan", &refusals)}
		if given.Until == nil {
			refusals.Refuse(at+".until", NoEnd)
		} else {
			made.until = *given.Until
		}
		h.areas = append(h.areas, made)
	}
	if err := refusals.Err(); err != nil {
		return nil, err
	}
	return h, nil
}

// age is the age given, zero for none, recording BadAge at path in refusals when it isn't longer than no time.
func age(given *config.Duration, path string, refusals *strict.Collector) time.Duration {
	if given == nil {
		return 0
	}
	if time.Duration(*given) <= 0 {
		refusals.Refuse(path, BadAge)
	}
	return time.Duration(*given)
}

// ID names the rule in its chain.
func (h *Hold) ID() string {
	return h.id
}

// Check refuses an event of the hold's kinds that a moderator rejected in review, holds one while its key is new, or
// while an area's hold holds it, and has no opinion on any other event.
func (h *Hold) Check(in policy.Input, f policy.Facts) (policy.Verdict, bool) {
	ev := in.Event
	if !slices.Contains(h.kinds, ev.Kind) {
		return policy.Verdict{}, false
	}
	if entry, isBanned := f.Bans().Match(bans.Event, ev.ID, in.Now); isBanned && entry.Why == h.rejection() {
		return policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: nostr.CodeBlocked, Words: h.rejected,
			Rule: h.rejection()}}, true
	}
	first, seen := f.FirstSeen(ev.PubKey)
	isNew := func(young time.Duration) bool { return !seen || in.Now.Sub(first) < young }
	if h.young > 0 && isNew(h.young) || h.first > 0 && f.Tally(h.firsts(ev.PubKey)).N < h.first {
		return policy.HoldFor("new-key"), true
	}
	for _, each := range h.areas {
		if in.Now.Before(each.until) && (each.young == 0 || isNew(each.young)) && names(ev, each.cell) {
			return policy.HoldFor("area"), true
		}
	}
	return policy.Verdict{}, false
}

// Commit counts an accepted event of the hold's kinds for its key, up to the first its new key's hold gives.
func (h *Hold) Commit(in policy.Input, w policy.FactsWriter) {
	if h.first == 0 || !slices.Contains(h.kinds, in.Event.Kind) {
		return
	}
	name := h.firsts(in.Event.PubKey)
	if accepted := w.Tally(name).N; accepted < h.first {
		w.SetTally(name, policy.Tally{N: accepted + 1})
	}
}

// rejection is the rule of the hold's refusal of an event a moderator rejected in review: "<id>.rejected", the why
// the rejection's ban gives.
func (h *Hold) rejection() string {
	return h.id + ".rejected"
}

// firsts names the tally of key's events the hold's chain accepted.
func (h *Hold) firsts(key string) string {
	return h.id + ":first:" + key
}

// names reports whether ev names a cell in the area cell: a g tag whose value is cell, or starts with it.
func names(ev nostr.Event, cell string) bool {
	return slices.ContainsFunc(ev.TagValues("g"), func(value string) bool { return strings.HasPrefix(value, cell) })
}
