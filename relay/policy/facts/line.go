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
	// Held records an event held for review.
	Held *heldPart `json:"held,omitempty"`
	// Approved records that a moderator approved the held event by this ID.
	Approved string `json:"approved,omitempty"`
	// Forget records that the store keeps nothing more of the held event by this ID.
	Forget string `json:"forget,omitempty"`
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
}

// heldPart is an event held for review: its ID, when the relay took it, its exact bytes, and every hold's reason.
type heldPart struct {
	ID      string       `json:"id"`
	At      *instant     `json:"at,omitempty"`
	Raw     []byte       `json:"raw,omitempty"`
	Reasons []reasonPart `json:"reasons,omitempty"`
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
		Published: instantOf(kept.Published), Expires: instantOf(kept.Expires), Freed: kept.Freed}
}

// address is the address p records.
func (p *addressPart) address() nostr.Address {
	return nostr.Address{Kind: nostr.Kind(p.Kind), PubKey: p.Key, Identifier: p.D}
}

// facts are what p records of its address.
func (p *addressPart) facts() policy.AddressFacts {
	return policy.AddressFacts{Category: p.Category, Published: p.Published.time(), Expires: p.Expires.time(),
		Freed: p.Freed}
}

// reasonParts are reasons as a line records them.
func reasonParts(reasons []nostr.Reason) []reasonPart {
	parts := make([]reasonPart, len(reasons))
	for index, r := range reasons {
		parts[index] = reasonPart{Code: r.Code, Words: r.Words, Rule: r.Rule, Field: r.Field, Retry: r.Retry}
	}
	return parts
}

// reasons are the reasons p records.
func (p *heldPart) reasons() []nostr.Reason {
	reasons := make([]nostr.Reason, len(p.Reasons))
	for index, r := range p.Reasons {
		reasons[index] = nostr.Reason{Code: r.Code, Words: r.Words, Rule: r.Rule, Field: r.Field, Retry: r.Retry}
	}
	return reasons
}
