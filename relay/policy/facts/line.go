package facts

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
)

// line is one line of the store's journal: every fact one write records, so a crash keeps the write whole or leaves
// it out. Each part says what a fact is now, never how it changed, so replaying the lines in order rebuilds the facts
// whatever the clock shows. A line holds one part or more, put in place in the order they're declared.
type line struct {
	// Seen records when the relay first took an event by a key.
	Seen *seenPart `json:"seen,omitempty"`
	// Address records what the relay keeps of an address, in place of what it kept.
	Address *addressPart `json:"address,omitempty"`
	// Tally records a tally a rule keeps, in place of what was kept.
	Tally *tallyPart `json:"tally,omitempty"`
	// Held records an event held for review.
	Held *heldPart `json:"held,omitempty"`
	// Approved records that a moderator approved the held event by this ID.
	Approved string `json:"approved,omitempty"`
	// Forget records that the store keeps nothing more of the held events by these IDs.
	Forget []string `json:"forget,omitempty"`
}

// isEmpty reports whether l holds no part: a write that records nothing.
func (l line) isEmpty() bool {
	return l.Seen == nil && l.Address == nil && l.Tally == nil && l.Held == nil && l.Approved == "" &&
		len(l.Forget) == 0
}

// seenPart is when the relay first took an event by Key.
type seenPart struct {
	Key string   `json:"key"`
	At  *instant `json:"at,omitempty"`
}

// addressPart is what the relay keeps of the address of Kind, Key and D.
type addressPart struct {
	Kind      int      `json:"kind"`
	Key       string   `json:"key"`
	D         string   `json:"d,omitempty"`
	Category  string   `json:"category,omitempty"`
	Published *instant `json:"published,omitempty"`
	Expires   *instant `json:"expires,omitempty"`
	Freed     bool     `json:"freed,omitempty"`
	Made      *instant `json:"made,omitempty"`
	ID        string   `json:"id,omitempty"`
	Renewals  int      `json:"renewals,omitempty"`
}

// tallyPart is the tally a rule keeps by Name: how many it has counted, and when it starts again from nothing.
type tallyPart struct {
	Name   string   `json:"name"`
	N      int      `json:"n,omitempty"`
	Lapses *instant `json:"lapses,omitempty"`
}

// heldPart is an event held for review: its ID, when the relay took it, its exact bytes, every hold's reason, when it
// lapses (NIP-40), if it does, and, for an event that has an address, which version of it the event is.
type heldPart struct {
	ID      string       `json:"id"`
	At      *instant     `json:"at,omitempty"`
	Raw     []byte       `json:"raw,omitempty"`
	Reasons []reasonPart `json:"reasons,omitempty"`
	Expires *instant     `json:"expires,omitempty"`
	Version *versionPart `json:"version,omitempty"`
}

// versionPart is which version of an address a held event is: the address of Kind, Key and D, and when the event
// was made, which with its ID orders it among the address's versions.
type versionPart struct {
	Kind    int    `json:"kind"`
	Key     string `json:"key"`
	D       string `json:"d,omitempty"`
	Created int64  `json:"created"`
}

// reasonPart is a hold's reason, field by field, so it comes back as it went in.
type reasonPart struct {
	Code  nostr.Code    `json:"code"`
	Words string        `json:"words"`
	Rule  string        `json:"rule,omitempty"`
	Field string        `json:"field,omitempty"`
	Retry time.Duration `json:"retry,omitempty"`
}

// instant is a time as a line keeps it: whole seconds since 1970 began, and the nanoseconds after them, so it comes
// back equal to the time written, whatever its year. A line leaves out the zero Time.
type instant struct {
	S int64 `json:"s"`
	N int64 `json:"n,omitempty"`
}

// instantOf is t as a line keeps it; nil for the zero Time.
func instantOf(t time.Time) *instant {
	if t.IsZero() {
		return nil
	}
	return &instant{S: t.Unix(), N: int64(t.Nanosecond())}
}

// time is the time i keeps, in UTC; the zero Time for nil.
func (i *instant) time() time.Time {
	if i == nil {
		return time.Time{}
	}
	return time.Unix(i.S, i.N).UTC()
}

// addressPartOf is what's kept of a, as a line records it.
func addressPartOf(a nostr.Address, kept policy.AddressFacts) *addressPart {
	return &addressPart{Kind: int(a.Kind), Key: a.PubKey, D: a.Identifier, Category: kept.Category,
		Published: instantOf(kept.Published), Expires: instantOf(kept.Expires), Freed: kept.Freed,
		Made: instantOf(kept.Made), ID: kept.ID, Renewals: kept.Renewals}
}

// address is the address p records.
func (p *addressPart) address() nostr.Address {
	return nostr.Address{Kind: nostr.Kind(p.Kind), PubKey: p.Key, Identifier: p.D}
}

// facts are what p records of its address.
func (p *addressPart) facts() policy.AddressFacts {
	return policy.AddressFacts{Category: p.Category, Published: p.Published.time(), Expires: p.Expires.time(),
		Freed: p.Freed, Made: p.Made.time(), ID: p.ID, Renewals: p.Renewals}
}

// tallyPartOf is the tally kept by name, as a line records it.
func tallyPartOf(name string, t policy.Tally) *tallyPart {
	return &tallyPart{Name: name, N: t.N, Lapses: instantOf(t.Lapses)}
}

// tally is the tally p records.
func (p *tallyPart) tally() policy.Tally {
	return policy.Tally{N: p.N, Lapses: p.Lapses.time()}
}

// reasonParts are reasons as a line records them.
func reasonParts(reasons []nostr.Reason) []reasonPart {
	parts := make([]reasonPart, len(reasons))
	for index, r := range reasons {
		parts[index] = reasonPart{Code: r.Code, Words: r.Words, Rule: r.Rule, Field: r.Field, Retry: r.Retry}
	}
	return parts
}

// heldPartOf is the hold of the event by id, as a line records it.
func heldPartOf(id string, held hold) *heldPart {
	part := &heldPart{ID: id, At: instantOf(held.at), Raw: held.raw, Reasons: reasonParts(held.reasons),
		Expires: instantOf(held.expires)}
	if v := held.version; v != nil {
		part.Version = &versionPart{Kind: int(v.address.Kind), Key: v.address.PubKey, D: v.address.Identifier,
			Created: v.created}
	}
	return part
}

// hold is the hold p records, approved when approved says so.
func (p *heldPart) hold(approved bool) hold {
	held := hold{at: p.At.time(), raw: p.Raw, reasons: make([]nostr.Reason, len(p.Reasons)),
		expires: p.Expires.time(), approved: approved}
	for index, r := range p.Reasons {
		held.reasons[index] = nostr.Reason{Code: r.Code, Words: r.Words, Rule: r.Rule, Field: r.Field, Retry: r.Retry}
	}
	if v := p.Version; v != nil {
		held.version = &version{address: nostr.Address{Kind: nostr.Kind(v.Kind), PubKey: v.Key, Identifier: v.D},
			created: v.Created}
	}
	return held
}
