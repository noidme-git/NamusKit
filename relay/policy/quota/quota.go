package quota

import (
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
)

// Version is what a Quota reads of one version of an item, through the program's reader: the slot it takes, and when
// it says its item was first published.
type Version struct {
	// Category is the category whose slot the version takes, such as a listing's category in a marketplace's
	// catalogue; empty when it takes none, as a sold or closed item takes none, so its slot is free.
	Category string
	// Published is when the version says its item was first published, as a published_at tag gives it; the zero
	// Time when it doesn't say.
	Published time.Time
}

// QuotaConfig configures a Quota. Its fields' JSON names are its options' in a profile.
type QuotaConfig struct {
	// ID names the rule in its chain; "quota" when it's empty.
	ID string `json:"id"`
	// Kinds are the kinds of the items it counts.
	Kinds []nostr.Kind `json:"kinds"`
	// ActivePerCategory is how many live items one key may have in each category; nil for no cap. An item is live
	// while its newest version takes a slot in a category, until it lapses at its expiry (NIP-40), or a deletion or
	// a moderator's takedown frees it.
	ActivePerCategory *int `json:"activePerCategory"`
	// Words are its refusals' words; each left empty is the rule's own.
	Words QuotaWords `json:"words"`
}

// QuotaWords are a Quota's refusals' words.
type QuotaWords struct {
	// Active refuses an item over its key's cap in a category: "too many live items in this category".
	Active string `json:"active"`
}

// The words a Quota gives when its configuration gives none.
const (
	defaultActiveWords = "too many live items in this category"
)

// Quota is the rule that caps what each author may keep and change. It reads the events of its kinds, and the
// deletions (NIP-09) of their items. It refuses, blocked, with "<id>.active": a version that takes a slot in a category
// in which its key has as many live items as the cap, unless its item holds a slot in that category already. It
// records, as its chain accepts an event, the slot each version takes.
type Quota struct {
	id      string
	kinds   []nostr.Kind
	read    func(nostr.Event) Version
	active  *int
	words   QuotaWords
	pending plan // what Check worked out for the event it decided last
}

// plan is what a Quota works out about one event: its verdict, if it has one, and what it records once its chain
// accepts the event.
type plan struct {
	id      string // the event's ID
	verdict policy.Verdict
	has     bool
	writes  []write
}

// write is what a plan records of one item.
type write struct {
	address nostr.Address
	facts   policy.AddressFacts
}

// NewQuota makes the Quota c configures, reading the versions of its items with read.
func NewQuota(c QuotaConfig, read func(nostr.Event) Version) (*Quota, error) {
	q := &Quota{id: or(c.ID, "quota"), kinds: slices.Clone(c.Kinds), read: read, active: c.ActivePerCategory,
		words: c.Words}
	q.words.Active = or(q.words.Active, defaultActiveWords)
	return q, nil
}

// ID names the rule in its chain.
func (q *Quota) ID() string {
	return q.id
}

// Check refuses a version over a cap, and has no opinion on any other event.
func (q *Quota) Check(in policy.Input, f policy.Facts) (policy.Verdict, bool) {
	q.pending = q.planFor(in, f)
	return q.pending.verdict, q.pending.has
}

// Commit records what Check worked out for in, once the chain accepts it.
func (q *Quota) Commit(in policy.Input, w policy.FactsWriter) {
	p := q.pending
	if p.id != in.Event.ID {
		p = q.planFor(in, w)
	}
	for _, each := range p.writes {
		w.SetAddress(each.address, each.facts)
	}
}

// planFor works out what the quota makes of in, on the facts f.
func (q *Quota) planFor(in policy.Input, f policy.Facts) plan {
	ev := in.Event
	p := plan{id: ev.ID}
	if !slices.Contains(q.kinds, ev.Kind) {
		return p
	}
	a, _ := ev.Address()
	kept, known := f.Address(a)
	v := q.read(ev)
	holds := known && kept.Category != "" && !kept.Freed && !lapsed(kept.Expires, in.Now)
	takes := v.Category != "" && !(holds && kept.Category == v.Category)
	if q.active != nil && takes && f.Live(ev.PubKey, v.Category) >= *q.active {
		return q.refuse(p, nostr.CodeBlocked, q.words.Active, "active")
	}
	p.writes = append(p.writes, write{a, policy.AddressFacts{Category: v.Category}})
	return p
}

// refuse is p refusing its event with code, in words, with the rule "<id>.<why>".
func (q *Quota) refuse(p plan, code nostr.Code, words, why string) plan {
	p.verdict = policy.Verdict{Action: policy.Reject, Reason: nostr.Reason{Code: code, Words: words,
		Rule: q.id + "." + why}}
	p.has = true
	p.writes = nil
	return p
}

// lapsed reports whether something that expires at expires has lapsed at now: it has an expiry, and now is at it or
// after it.
func lapsed(expires, now time.Time) bool {
	return !expires.IsZero() && !now.Before(expires)
}

// or is text, or fallback when it's empty.
func or(text, fallback string) string {
	if text == "" {
		return fallback
	}
	return text
}
