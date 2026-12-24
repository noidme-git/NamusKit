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
	// PublishedAtFixed makes each version of an item say the published date its first version said, or none when
	// that said none, so an edit can't move the item up a search that orders items by it.
	PublishedAtFixed bool `json:"publishedAtFixed"`
	// Words are its refusals' words; each left empty is the rule's own.
	Words QuotaWords `json:"words"`
}

// QuotaWords are a Quota's refusals' words.
type QuotaWords struct {
	// Active refuses an item over its key's cap in a category: "too many live items in this category".
	Active string `json:"active"`
	// Published refuses a version that moves its item's published date: "an edit must keep the item's first
	// published date".
	Published string `json:"published"`
}

// The words a Quota gives when its configuration gives none.
const (
	defaultActiveWords    = "too many live items in this category"
	defaultPublishedWords = "an edit must keep the item's first published date"
)

// Quota is the rule that caps what each author may keep and change. It reads the events of its kinds, and the
// deletions (NIP-09) of their items. It refuses, blocked:
//   - with "<id>.published@published_at", a version that says a published date other than its item's first version
//     said, when its configuration fixes the date;
//   - with "<id>.active", a version that takes a slot in a category in which its key has as many live items as the
//     cap, unless its item holds a slot in that category already.
//
// An item is what the relay keeps at one address, from the first version it takes there until a deletion or a
// moderator's takedown frees the address; a version the relay takes after that starts a new item.
//
// As its chain accepts an event, it records what the event teaches the relay (policy.FactsWriter.SetAddress): the slot
// a version takes, which a sold or closed version gives up, when the version lapses, which version is its item's
// newest, and the published date its item's first version said; and, for a deletion, the slot of each item of its
// author's it names by address, unless the item's newest version was made after the deletion. A version older than the newest the relay keeps of its item is one the relay
// drops: the quota has no opinion on it, and records nothing.
type Quota struct {
	id      string
	kinds   []nostr.Kind
	read    func(nostr.Event) Version
	active  *int
	fixed   bool // whether each version must say its item's first published date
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
		fixed: c.PublishedAtFixed, words: c.Words}
	q.words.Active = or(q.words.Active, defaultActiveWords)
	q.words.Published = or(q.words.Published, defaultPublishedWords)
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

// deletionKind is the kind of a deletion (NIP-09).
const deletionKind nostr.Kind = 5

// planFor works out what the quota makes of in, on the facts f.
func (q *Quota) planFor(in policy.Input, f policy.Facts) plan {
	ev := in.Event
	p := plan{id: ev.ID}
	switch {
	case ev.Kind == deletionKind:
		p.writes = q.freedBy(ev, f)
		return p
	case !slices.Contains(q.kinds, ev.Kind):
		return p
	}
	a, _ := ev.Address()
	kept, known := f.Address(a)
	if known && !isNewer(ev, kept) {
		return p // a version the relay drops, as it keeps a newer one, or a deletion made after it
	}
	v := q.read(ev)
	edit := known && !kept.Freed // a newer version of the item the relay keeps there, not the first of a new one
	published := v.Published
	if edit {
		published = kept.Published
	}
	if q.fixed && !v.Published.Equal(published) {
		return refuse(p, nostr.Reason{Code: nostr.CodeBlocked, Words: q.words.Published, Rule: q.rule("published"),
			Field: "published_at"})
	}
	holds := edit && kept.Category != "" && !lapsed(kept.Expires, in.Now)
	takes := v.Category != "" && !(holds && kept.Category == v.Category)
	if q.active != nil && takes && f.Live(ev.PubKey, v.Category) >= *q.active {
		return refuse(p, nostr.Reason{Code: nostr.CodeBlocked, Words: q.words.Active, Rule: q.rule("active")})
	}
	p.writes = append(p.writes, write{a, policy.AddressFacts{Category: v.Category, Published: published,
		Expires: expiry(ev), Made: madeAt(ev), ID: ev.ID}})
	return p
}

// freedBy is what a deletion records: each item of the quota's kinds it names by address (an a tag), its author's
// own, which the relay keeps, freed, unless its newest version was made after the deletion, which the deletion leaves
// live (NIP-09). A deletion that names an item by its version's ID alone (an e tag) frees nothing here.
func (q *Quota) freedBy(deletion nostr.Event, f policy.Facts) []write {
	var writes []write
	for _, text := range deletion.TagValues("a") {
		a, err := nostr.ParseAddress(text)
		if err != nil || a.PubKey != deletion.PubKey || !slices.Contains(q.kinds, a.Kind) {
			continue
		}
		kept, known := f.Address(a)
		if !known || madeAt(deletion).Before(kept.Made) {
			continue
		}
		kept.Freed, kept.Made, kept.ID = true, madeAt(deletion), ""
		writes = append(writes, write{a, kept})
	}
	return writes
}

// isNewer reports whether ev is newer than the newest version kept says its address has, as NIP-01 orders an
// address's versions: made later, or in the same second with the lower ID. After a deletion freed the address, a
// version made in the deletion's second or before it isn't newer (NIP-09).
func isNewer(ev nostr.Event, kept policy.AddressFacts) bool {
	made := madeAt(ev)
	return made.After(kept.Made) || made.Equal(kept.Made) && kept.ID != "" && ev.ID < kept.ID
}

// madeAt is when ev says it was made: its created_at.
func madeAt(ev nostr.Event) time.Time {
	return time.Unix(ev.CreatedAt, 0).UTC()
}

// expiry is when ev lapses (NIP-40); the zero Time for never, and for an expiration the Expiry rule refuses.
func expiry(ev nostr.Event) time.Time {
	seconds, has, err := ev.Expiration()
	if !has || err != nil {
		return time.Time{}
	}
	return time.Unix(seconds, 0).UTC()
}

// rule is the reference of the quota's refusal why: "<id>.<why>".
func (q *Quota) rule(why string) string {
	return q.id + "." + why
}

// refuse is p refusing its event for reason, recording nothing.
func refuse(p plan, reason nostr.Reason) plan {
	p.verdict, p.has, p.writes = policy.Verdict{Action: policy.Reject, Reason: reason}, true, nil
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
