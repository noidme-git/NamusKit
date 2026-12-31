package quota

import (
	"slices"
	"strconv"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Reader is how a Quota reads the versions of its items: the program's own reader of the events its profile counts,
// such as its listings' reader and catalogue.
type Reader struct {
	// Published is when a version says its item was first published, as a published_at tag gives it; the zero Time
	// when it doesn't say. It mustn't be nil.
	Published func(nostr.Event) time.Time
	// Category is the category whose slot a version takes, such as a listing's category in a marketplace's
	// catalogue; empty when it takes none, as a sold or closed item takes none, so its slot is free. Nil when the
	// program names no categories, as one with no catalogue: then no version takes a slot, so a Quota refuses the caps
	// that bind only versions that take one (NoCategories).
	Category func(nostr.Event) string
}

// version is what a Quota reads of one version of an item with its Reader.
type version struct {
	category  string    // the category whose slot it takes; empty for none
	published time.Time // when it says its item was first published; the zero Time when it doesn't say
}

// QuotaConfig configures a Quota. Its fields' JSON names are its options' in a profile. Each cap is nil for none,
// and 0 takes nothing; a day is a calendar day in UTC.
type QuotaConfig struct {
	// ID names the rule in its chain; "quota" when it's empty.
	ID string `json:"id"`
	// Kinds are the kinds of the items it counts, each replaceable or addressable, so each version has its item's
	// address.
	Kinds []nostr.Kind `json:"kinds"`
	// ActivePerCategory is how many live items one key may have in each category. An item is live while its newest
	// version takes a slot in a category, until it lapses at its expiry (NIP-40), or a deletion or a moderator's
	// takedown frees it.
	ActivePerCategory *int `json:"activePerCategory"`
	// NewPerDay is how many new items one key may start a day. An item is new with its first version, and with the
	// first after a deletion or a takedown freed it.
	NewPerDay *int `json:"newPerDay"`
	// NewKey caps the new items of a key the relay first took an event by lately more tightly.
	NewKey *NewKeyQuota `json:"newKey"`
	// EditsPerAddressPerDay is how many newer versions of one item may come a day. A version that takes no slot, as
	// a sold one, always passes, and counts.
	EditsPerAddressPerDay *int `json:"editsPerAddressPerDay"`
	// RenewalsPerAddress is how many versions of one item may put its expiry later, or take it away. A version that
	// takes no slot always passes, and counts.
	RenewalsPerAddress *int `json:"renewalsPerAddress"`
	// NewKeysPerNetworkPerDay is how many keys may start their first item from one network a day. A key is new until
	// its first item of these kinds, whether the relay takes it or holds it for review, whatever else it sent first,
	// such as a profile; an event that came by no client's network, such as an import, counts for none. The quota
	// knows a key's items from when this cap is configured: a key with items from before is new once more, at its
	// next one.
	NewKeysPerNetworkPerDay *int `json:"newKeysPerNetworkPerDay"`
	// PublishedAtFixed makes each version of an item say the published date its first version said, or none when
	// that said none, so an edit can't move the item up a search that orders items by it.
	PublishedAtFixed bool `json:"publishedAtFixed"`
	// Words are its refusals' words; each left empty is the rule's own.
	Words QuotaWords `json:"words"`
}

// NewKeyQuota is a cap on the new items of a key the relay first took an event by lately, or never, tighter than the
// day's.
type NewKeyQuota struct {
	// YoungerThan is how long a key stays new after the relay first takes an event by it (policy.Facts.FirstSeen),
	// such as "7d".
	YoungerThan *config.Duration `json:"youngerThan"`
	// NewPerDay is how many new items a new key may start a day.
	NewPerDay *int `json:"newPerDay"`
}

// QuotaWords are a Quota's refusals' words.
type QuotaWords struct {
	// Active refuses an item over its key's cap in a category: "too many live items in this category".
	Active string `json:"active"`
	// Published refuses a version that moves its item's published date: "an edit must keep the item's first
	// published date".
	Published string `json:"published"`
	// Renewals refuses a renewal over its item's cap: "this item can't be renewed again".
	Renewals string `json:"renewals"`
	// Network refuses a new key over its network's cap for the day: "too many new keys from this network today".
	Network string `json:"network"`
	// New refuses a new item over its key's cap for the day: "too many new items today".
	New string `json:"new"`
	// NewKey refuses a new key's new item over its cap for the day: "too many new items today for a new key".
	NewKey string `json:"newKey"`
	// Edits refuses an edit over its item's cap for the day: "too many edits to this item today".
	Edits string `json:"edits"`
}

// The words a Quota gives when its configuration gives none.
const (
	defaultActiveWords    = "too many live items in this category"
	defaultPublishedWords = "an edit must keep the item's first published date"
	defaultRenewalsWords  = "this item can't be renewed again"
	defaultNetworkWords   = "too many new keys from this network today"
	defaultNewWords       = "too many new items today"
	defaultNewKeyWords    = "too many new items today for a new key"
	defaultEditsWords     = "too many edits to this item today"
)

// What NewQuota refuses a configuration with, each at its option's path. None repeats a value.
const (
	// NoKinds is a quota with no kinds to count.
	NoKinds strict.Problem = "no kinds"
	// BadKind is a kind whose events have no address: neither replaceable nor addressable.
	BadKind strict.Problem = "a kind whose events have no address"
	// NoCaps is a quota with no cap, which would cap nothing.
	NoCaps strict.Problem = "no caps: a quota caps some of what each key keeps and changes"
	// BadMost is a cap below 0.
	BadMost strict.Problem = "a most below 0"
	// NoAge is a new key's cap that doesn't say how long a key stays new.
	NoAge strict.Problem = "no age: a new key's cap says how long a key stays new"
	// BadAge is a new key's age that isn't longer than no time.
	BadAge strict.Problem = "an age that isn't longer than no time"
	// NoMost is a new key's cap that doesn't say how many new items it takes a day.
	NoMost strict.Problem = "no most: a new key's cap says how many new items it takes a day"
	// NoCategories is a cap that binds only versions that take a slot in a category, a key's live items in each, an
	// item's edits or its renewals, in a quota whose Reader names no categories, so it would bind nothing.
	NoCategories strict.Problem = "no categories: this cap binds only versions that take a slot in one"
)

// Quota is the rule that caps what each key may keep and change. It reads the versions of the items of its kinds, and
// the deletions (NIP-09) that free them. It refuses, in this order, blocked:
//   - "<id>.published@published_at": a version that says a published date other than its item's first version said,
//     when its configuration fixes the date;
//   - "<id>.active": a version that takes a slot in a category in which its key has as many live items as the cap,
//     unless its item holds a slot in that category already;
//   - "<id>.renewals": a version that puts its item's expiry later, or takes it away, once its item has had as many
//     renewals as the cap;
//
// and rate-limited, until the next midnight in UTC, which its retry gives:
//   - "<id>.network": a key's first item of the quota's kinds, from a network that has sent as many keys' first
//     items today as the cap;
//   - "<id>.new-key" and "<id>.new": a new item, once its key has started as many today as the cap, the new key's
//     cap while its key is new;
//   - "<id>.edits": a newer version of an item that has had as many today as the cap.
//
// An event a moderator approved (policy.Facts.Approved) was counted as its chain held it, so as the relay imports it,
// on that day or a later one, it meets no daily cap and counts again toward none: only its slot, published date and
// renewals are checked, and recorded, as any version's are.
//
// An item is what the relay keeps at one address, from the first version it takes there until a deletion or a
// moderator's takedown frees the address; a version the relay takes after that starts a new item. A version older
// than the newest the relay keeps of its item is one the relay drops (nostr.Event.Replaces): the quota has no opinion
// on it.
//
// As its chain accepts an event, and only then, it records what the event teaches the relay: through
// policy.FactsWriter.SetAddress, the slot a version takes, which a sold or closed version gives up, when it lapses,
// which version is its item's newest, its item's first published date and its renewals; or, for a deletion, the slot of
// each item of its author's it names by address, unless that item's newest version was made after it; and, through
// policy.FactsWriter.SetTally, what its daily caps count, in tallies named "<id>:new:<key>", "<id>:edits:<address>" and
// "<id>:network:<network>", and, from a key's first item on, a tally named "<id>:started:<key>" that never lapses, by
// which it knows the key is new no more, until a relay forgets it to keep its facts within their bound
// (policy.FactsWriter.SetTally): then the key's next new item counts toward its network's new keys again. As its chain
// holds an event for review, it records only those tallies (policy.HoldCommitter), so the events a key sends for review
// count toward its caps as those the relay takes do, and a key, or a network, can't send more for review a day than it
// could have had taken: a held version of an item the relay doesn't keep starts a new item, and a version made while
// one waits for review (policy.Facts.HeldAt) is an edit of that item.
type Quota struct {
	id       string
	kinds    []nostr.Kind
	read     Reader
	active   *int
	fresh    *int          // the day's cap on a new key's new items
	young    time.Duration // how long a key stays new; with fresh
	daily    *int          // the day's cap on a key's new items
	edits    *int
	renewals *int
	network  *int
	fixed    bool // whether each version must say its item's first published date
	words    QuotaWords
	pending  plan // what Check worked out for the event it decided last
}

// plan is what a Quota works out about one event: its verdict, if it has one, and what it records once its chain
// accepts the event, its writes and its tallies, or holds it for review, its tallies alone.
type plan struct {
	id      string // the event's ID
	verdict policy.Verdict
	has     bool
	writes  []write
	tallies []tally
}

// write is what a plan records of one item.
type write struct {
	address nostr.Address
	facts   policy.AddressFacts
}

// tally is what a plan records of one of the quota's tallies.
type tally struct {
	name  string
	tally policy.Tally
}

// NewQuota makes the Quota c configures, reading the versions of its items with read, whose Published mustn't be nil.
// It refuses, as a strict.Errors: no kinds (NoKinds, at $.kinds), or one whose events have no address (BadKind, at
// its path); no cap (NoCaps, at $); a cap below 0 (BadMost, at its path); with a read that names no categories, a cap
// on a key's live items in each category, an item's edits a day or its renewals (NoCategories, at its path); and a
// new key's cap with no age (NoAge) or one that isn't longer than no time (BadAge), at $.newKey.youngerThan, or with
// no most (NoMost) or one below 0 (BadMost), at $.newKey.newPerDay.
func NewQuota(c QuotaConfig, read Reader) (*Quota, error) {
	if read.Published == nil {
		panic("quota: NewQuota needs a reader of published dates")
	}
	var refusals strict.Collector
	if len(c.Kinds) == 0 {
		refusals.Refuse("$.kinds", NoKinds)
	}
	for index, kind := range c.Kinds {
		if class := kind.Class(); class != nostr.Replaceable && class != nostr.Addressable {
			refusals.Refuse("$.kinds["+strconv.Itoa(index)+"]", BadKind)
		}
	}
	if c.ActivePerCategory == nil && c.NewPerDay == nil && c.NewKey == nil && c.EditsPerAddressPerDay == nil &&
		c.RenewalsPerAddress == nil && c.NewKeysPerNetworkPerDay == nil && !c.PublishedAtFixed {
		refusals.Refuse("$", NoCaps)
	}
	for _, each := range []struct {
		path string
		most *int
	}{
		{"$.activePerCategory", c.ActivePerCategory}, {"$.newPerDay", c.NewPerDay},
		{"$.editsPerAddressPerDay", c.EditsPerAddressPerDay}, {"$.renewalsPerAddress", c.RenewalsPerAddress},
		{"$.newKeysPerNetworkPerDay", c.NewKeysPerNetworkPerDay},
	} {
		if each.most != nil && *each.most < 0 {
			refusals.Refuse(each.path, BadMost)
		}
	}
	if read.Category == nil { // no version takes a slot, so these caps bind nothing
		for _, each := range []struct {
			path string
			most *int
		}{
			{"$.activePerCategory", c.ActivePerCategory}, {"$.editsPerAddressPerDay", c.EditsPerAddressPerDay},
			{"$.renewalsPerAddress", c.RenewalsPerAddress},
		} {
			if each.most != nil {
				refusals.Refuse(each.path, NoCategories)
			}
		}
	}
	q := &Quota{id: or(c.ID, "quota"), kinds: slices.Clone(c.Kinds), read: read, active: c.ActivePerCategory,
		daily: c.NewPerDay, edits: c.EditsPerAddressPerDay, renewals: c.RenewalsPerAddress,
		network: c.NewKeysPerNetworkPerDay, fixed: c.PublishedAtFixed, words: wordsOf(c.Words)}
	if c.NewKey != nil {
		q.fresh, q.young = c.NewKey.NewPerDay, newKeyAge(c.NewKey, &refusals)
	}
	if err := refusals.Err(); err != nil {
		return nil, err
	}
	return q, nil
}

// newKeyAge is how long a key stays new under the new key's cap n, recording what's wrong with n in refusals.
func newKeyAge(n *NewKeyQuota, refusals *strict.Collector) time.Duration {
	var age time.Duration
	switch {
	case n.YoungerThan == nil:
		refusals.Refuse("$.newKey.youngerThan", NoAge)
	case time.Duration(*n.YoungerThan) <= 0:
		refusals.Refuse("$.newKey.youngerThan", BadAge)
	default:
		age = time.Duration(*n.YoungerThan)
	}
	switch {
	case n.NewPerDay == nil:
		refusals.Refuse("$.newKey.newPerDay", NoMost)
	case *n.NewPerDay < 0:
		refusals.Refuse("$.newKey.newPerDay", BadMost)
	}
	return age
}

// wordsOf is given, each left empty being the rule's own.
func wordsOf(given QuotaWords) QuotaWords {
	return QuotaWords{
		Active:    or(given.Active, defaultActiveWords),
		Published: or(given.Published, defaultPublishedWords),
		Renewals:  or(given.Renewals, defaultRenewalsWords),
		Network:   or(given.Network, defaultNetworkWords),
		New:       or(given.New, defaultNewWords),
		NewKey:    or(given.NewKey, defaultNewKeyWords),
		Edits:     or(given.Edits, defaultEditsWords),
	}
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

// Commit records what Check worked out for in, once its chain accepts it: the slot its version takes, and its counts.
// It records nothing for an event Check didn't decide last: its chain commits an event right after deciding it, and
// by then the facts have changed, so working its plan out again would count wrong.
func (q *Quota) Commit(in policy.Input, w policy.FactsWriter) {
	if q.pending.id != in.Event.ID {
		return
	}
	for _, each := range q.pending.writes {
		w.SetAddress(each.address, each.facts)
	}
	q.pending.count(w)
}

// CommitHold records what Check worked out for in, once its chain holds it for review: its counts, as an accepted
// event's, so what a key sends for review counts toward its caps; but never the slot its version would take, which
// only the relay's taking it does. Like Commit, it records nothing for an event Check didn't decide last.
func (q *Quota) CommitHold(in policy.Input, w policy.FactsWriter) {
	if q.pending.id == in.Event.ID {
		q.pending.count(w)
	}
}

// count records the plan's tallies through w.
func (p plan) count(w policy.FactsWriter) {
	for _, each := range p.tallies {
		w.SetTally(each.name, each.tally)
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
	if known && !ev.Replaces(kept.Made.Unix(), kept.ID) {
		return p // a version the relay drops, as it keeps a newer one, or a deletion made after it
	}
	v := q.versionOf(ev)
	edit := known && !kept.Freed // a newer version of the item the relay keeps there, not the first of a new one
	next := policy.AddressFacts{Category: v.category, Published: v.published, Expires: expiry(ev), Made: madeAt(ev),
		ID: ev.ID}
	if edit {
		next.Published, next.Renewals = kept.Published, kept.Renewals
	}
	if q.fixed && !v.published.Equal(next.Published) {
		return refuse(p, nostr.Reason{Code: nostr.CodeBlocked, Words: q.words.Published, Rule: q.rule("published"),
			Field: "published_at"})
	}
	holds := edit && kept.Category != "" && !lapsed(kept.Expires, in.Now)
	takes := v.category != "" && !(holds && kept.Category == v.category)
	if q.active != nil && takes && f.Live(ev.PubKey, v.category) >= *q.active {
		return refuse(p, nostr.Reason{Code: nostr.CodeBlocked, Words: q.words.Active, Rule: q.rule("active")})
	}
	if edit && !kept.Expires.IsZero() && (next.Expires.IsZero() || next.Expires.After(kept.Expires)) {
		if q.renewals != nil && v.category != "" && kept.Renewals >= *q.renewals {
			return refuse(p, nostr.Reason{Code: nostr.CodeBlocked, Words: q.words.Renewals, Rule: q.rule("renewals")})
		}
		next.Renewals++
	}
	if !f.Approved(ev.ID) { // an event a moderator approved was counted as its chain held it
		if p = q.countToday(p, in, f, edit || f.HeldAt(a), v); p.has {
			return p
		}
	}
	p.writes = append(p.writes, write{a, next})
	return p
}

// versionOf is what the quota's Reader reads of ev, a version of an item of its kinds: no category when it names none.
func (q *Quota) versionOf(ev nostr.Event) version {
	v := version{published: q.read.Published(ev)}
	if q.read.Category != nil {
		v.category = q.read.Category(ev)
	}
	return v
}

// countToday is p counting in, a version of an item of the quota's kinds, toward the quota's daily caps, on the facts
// f, or refusing it, rate-limited, when it's over one: edit says it's a later version of an item the quota counted,
// which the relay keeps at its address or holds a version of for review, and v is what the quota's reader read of it.
func (q *Quota) countToday(p plan, in policy.Input, f policy.Facts, edit bool, v version) plan {
	ev := in.Event
	if started := q.id + ":started:" + ev.PubKey; q.network != nil && f.Tally(started).N == 0 {
		if !edit && in.Source.Network != "" { // the key's first item, which its network brings in
			name := "network:" + in.Source.Network
			n := q.today(f, name, in.Now)
			if n >= *q.network {
				return q.later(p, in.Now, q.words.Network, "network")
			}
			q.add(&p, name, n, in.Now)
		}
		p.tallies = append(p.tallies, tally{started, policy.Tally{N: 1}}) // for good: the key is new no more
	}
	switch {
	case !edit && (q.daily != nil || q.fresh != nil):
		name := "new:" + ev.PubKey
		n := q.today(f, name, in.Now)
		if q.isNew(ev.PubKey, in.Now, f) && n >= *q.fresh {
			return q.later(p, in.Now, q.words.NewKey, "new-key")
		}
		if q.daily != nil && n >= *q.daily {
			return q.later(p, in.Now, q.words.New, "new")
		}
		q.add(&p, name, n, in.Now)
	case edit && q.edits != nil:
		a, _ := ev.Address()
		name := "edits:" + a.String()
		n := q.today(f, name, in.Now)
		if v.category != "" && n >= *q.edits { // a version that takes no slot always passes, and counts
			return q.later(p, in.Now, q.words.Edits, "edits")
		}
		q.add(&p, name, n, in.Now)
	}
	return p
}

// isNew reports whether key is new at now under the new key's cap: the relay first took an event by it less than the
// cap's age before, or never.
func (q *Quota) isNew(key string, now time.Time, f policy.Facts) bool {
	if q.fresh == nil {
		return false
	}
	first, seen := f.FirstSeen(key)
	return !seen || now.Sub(first) < q.young
}

// today is how many the quota's daily tally name has counted today, at now.
func (q *Quota) today(f policy.Facts, name string, now time.Time) int {
	return f.Tally(q.id + ":" + name).Count(now)
}

// add plans one more for today, at now, on the quota's daily tally name, which has counted n today.
func (q *Quota) add(p *plan, name string, n int, now time.Time) {
	p.tallies = append(p.tallies, tally{q.id + ":" + name, policy.Tally{N: n + 1, Lapses: midnightAfter(now)}})
}

// later is p refusing its event, rate-limited until the midnight after now, in words, for why.
func (q *Quota) later(p plan, now time.Time, words, why string) plan {
	return refuse(p, nostr.Reason{Code: nostr.CodeRateLimited, Words: words, Rule: q.rule(why),
		Retry: midnightAfter(now).Sub(now)})
}

// midnightAfter is the first midnight in UTC after now, when the quota's daily tallies start again.
func midnightAfter(now time.Time) time.Time {
	return now.UTC().Truncate(24 * time.Hour).Add(24 * time.Hour)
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
	p.verdict, p.has, p.writes, p.tallies = policy.Verdict{Action: policy.Reject, Reason: reason}, true, nil, nil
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
