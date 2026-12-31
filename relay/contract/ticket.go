package contract

import (
	"encoding/json"
	"errors"
	"strconv"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// DraftVersion is the version of a ticket draft's format, its "v".
const DraftVersion = 1

// MaxDraftBytes is the longest a ticket draft's JSON may be, in bytes: 16 KiB, room for a few hundred references.
const MaxDraftBytes = 16 << 10

// The problems a ticket draft is refused with, beside strict's, and nostr's NoValue, NotLowercaseHex, NotAnAddress
// and NotAddressable. Each says what the value must be, never what it was.
const (
	// UnsupportedVersion is a draft whose "v" isn't DraftVersion.
	UnsupportedVersion strict.Problem = `not a version this reader takes: "v" is 1`
	// UnknownRefType is a reference whose type isn't event, address, blob or key.
	UnknownRefType strict.Problem = "not a type of reference: event, address, blob or key"
	// BadName is a reason, class or source that isn't a name as a reason's rules are written (nostr.Reason): one or
	// more lowercase letters, digits, "." and "-".
	BadName strict.Problem = `not a name: lowercase letters, digits, "." and "-"`
	// BadField is a field that isn't one as a reason names it (nostr.Reason): one or more lowercase letters, digits,
	// "_" and "-".
	BadField strict.Problem = `not a field: lowercase letters, digits, "_" and "-"`
	// TooLong is a draft whose JSON is longer than MaxDraftBytes.
	TooLong strict.Problem = "longer than a ticket draft may be"
)

// TicketDraft is what a relay service writes down for a moderator to look at: what it's about and why, the clock
// class that says how soon someone must act, which part of the relay wrote it and when, and what else the relay
// holds that bears on it. The moderation worker reads each draft into a case. A draft holds no content, only
// references: not the text a rule matched, nor a message or a photo, so a draft that leaks gives nothing away.
//
// Its JSON is read and written strictly, as a file of the relay's is: ParseTicketDraft and UnmarshalJSON refuse an
// unknown key, a key in another case or given twice, a "v" other than DraftVersion, and a value that breaks the rules
// Validate gives, each at its JSON path; and MarshalJSON writes only a draft Validate passes, always in the same
// form, so the same draft gives the same bytes.
type TicketDraft struct {
	// Subject is what the ticket is about: an event, an address, a blob or a key.
	Subject Ref
	// ReasonID names why: the rule or the label that found it, such as "content.phone", written as a reason's rule
	// is (nostr.Reason).
	ReasonID string
	// Field names what of the subject the rule read: a tag's name, or "content", as a reason names it; empty for
	// none.
	Field string
	// Class names the clock class, which says how soon a moderator must act, as the instance's moderation clocks name
	// it, written as ReasonID is.
	Class string
	// Source names the part of the relay that wrote the draft, such as "policy" or "blob.safety", written as ReasonID
	// is.
	Source string
	// At is when the draft was written. Its JSON gives it in RFC 3339, in UTC.
	At time.Time
	// Refs lists what else the relay holds that bears on the ticket, such as the author's key or the photos an event
	// names; nil for nothing.
	Refs []Ref
}

// Ref names something a relay holds: an event, an address, a blob or a key.
type Ref struct {
	// Type is what Value names.
	Type RefType `json:"type"`
	// Value names it: an event's ID, a blob's SHA-256 or a public key, each as 64 lowercase hex digits; or an
	// address, "kind:pubkey:d".
	Value string `json:"value"`
}

// RefType is what a Ref names.
type RefType string

const (
	// RefEvent is an event, by its ID.
	RefEvent RefType = "event"
	// RefAddress is every version of a replaceable or addressable event, by its address.
	RefAddress RefType = "address"
	// RefBlob is a blob, by the SHA-256 of its bytes.
	RefBlob RefType = "blob"
	// RefKey is a public key.
	RefKey RefType = "key"
)

// UnmarshalText reads a RefType, and refuses any other text with UnknownRefType.
func (t *RefType) UnmarshalText(text []byte) error {
	switch refType := RefType(text); refType {
	case RefEvent, RefAddress, RefBlob, RefKey:
		*t = refType
		return nil
	}
	return UnknownRefType
}

// wireDraft is a draft as its JSON gives it.
type wireDraft struct {
	V        int       `json:"v"`
	Subject  Ref       `json:"subject"`
	ReasonID string    `json:"reasonID"`
	Field    string    `json:"field,omitempty"`
	Class    string    `json:"class"`
	Source   string    `json:"source"`
	At       time.Time `json:"at"`
	Refs     []Ref     `json:"refs,omitempty"`
}

// ParseTicketDraft reads raw, one JSON object no longer than MaxDraftBytes, as a draft, strictly, as TicketDraft
// says, and takes only a draft Validate passes, so MarshalJSON writes every draft it takes. A refusal is a
// strict.Errors, each at its JSON path; TooLong, at $, for raw longer than MaxDraftBytes, which it doesn't read.
func ParseTicketDraft(raw []byte) (TicketDraft, error) {
	if len(raw) > MaxDraftBytes {
		return TicketDraft{}, strict.Errors{{Path: "$", Problem: TooLong}}
	}
	var wire wireDraft
	if err := strict.DecodeFile(raw, &wire); err != nil {
		return TicketDraft{}, err
	}
	if wire.V != DraftVersion {
		return TicketDraft{}, strict.Errors{{Path: "$.v", Problem: UnsupportedVersion}}
	}
	draft := TicketDraft{Subject: wire.Subject, ReasonID: wire.ReasonID, Field: wire.Field, Class: wire.Class,
		Source: wire.Source, At: wire.At, Refs: wire.Refs}
	if err := draft.Validate(); err != nil {
		return TicketDraft{}, err
	}
	return draft, nil
}

// UnmarshalJSON reads raw as ParseTicketDraft does, so that no decoder takes a draft ParseTicketDraft refuses.
func (d *TicketDraft) UnmarshalJSON(raw []byte) error {
	draft, err := ParseTicketDraft(raw)
	if err != nil {
		return err
	}
	*d = draft
	return nil
}

// MarshalJSON writes the draft as ParseTicketDraft reads it: its "v", then its values in the order TicketDraft gives
// them, with no space, leaving out a Field and Refs it doesn't have, and At in RFC 3339 in UTC. It writes nothing,
// and returns Validate's refusals, for a draft Validate refuses.
func (d TicketDraft) MarshalJSON() ([]byte, error) {
	return d.encode()
}

// Validate returns the draft's refusals as a strict.Errors, each at the JSON path its value takes, or nil when there
// are none: nostr.NoValue for a subject, reason, class, source or time it doesn't give; UnknownRefType for a reference
// of another type; nostr.NotLowercaseHex for an event's ID, a blob's hash or a key that isn't 64 lowercase hex
// digits, and nostr.NotAnAddress or nostr.NotAddressable for an address ParseAddress refuses; BadName for a reason,
// class or source that isn't a name, and BadField for a field that isn't one; strict.ValueRefused, at $.at, for a
// time RFC 3339 can't write in UTC, before year 0 or after 9999; and TooLong, at $, for a draft whose JSON, as
// MarshalJSON writes it, is longer than MaxDraftBytes.
func (d TicketDraft) Validate() error {
	_, err := d.encode()
	return err
}

// encode checks the draft's values, then writes its JSON, and refuses it when it's longer than MaxDraftBytes.
func (d TicketDraft) encode() ([]byte, error) {
	var refusals strict.Collector
	d.check(&refusals)
	if err := refusals.Err(); err != nil {
		return nil, err
	}
	written, err := json.Marshal(wireDraft{V: DraftVersion, Subject: d.Subject, ReasonID: d.ReasonID, Field: d.Field,
		Class: d.Class, Source: d.Source, At: d.At.UTC(), Refs: d.Refs})
	if err != nil {
		return nil, strict.Errors{{Path: "$.at", Problem: strict.ValueRefused}}
	}
	if len(written) > MaxDraftBytes {
		return nil, strict.Errors{{Path: "$", Problem: TooLong}}
	}
	return written, nil
}

// check records the draft's values' refusals, in the order its JSON gives them.
func (d TicketDraft) check(refusals *strict.Collector) {
	if d.Subject == (Ref{}) {
		refusals.Refuse("$.subject", nostr.NoValue)
	} else {
		d.Subject.check("$.subject", refusals)
	}
	checkName("$.reasonID", d.ReasonID, refusals)
	if d.Field != "" && !isReference("x", d.Field) {
		refusals.Refuse("$.field", BadField)
	}
	checkName("$.class", d.Class, refusals)
	checkName("$.source", d.Source, refusals)
	if d.At.IsZero() {
		refusals.Refuse("$.at", nostr.NoValue)
	}
	for index, ref := range d.Refs {
		if refusals.IsFull() {
			return
		}
		ref.check("$.refs["+strconv.Itoa(index)+"]", refusals)
	}
}

// Validate returns nil when the reference names something as its Type says, or else its problem: UnknownRefType for
// another type; nostr.NotLowercaseHex for an event's ID, a blob's hash or a key that isn't 64 lowercase hex digits;
// and nostr.NotAnAddress or nostr.NotAddressable for an address ParseAddress refuses.
func (r Ref) Validate() error {
	if _, problem := r.refusal(); problem != "" {
		return problem
	}
	return nil
}

// check records the reference's refusal, under path.
func (r Ref) check(path string, refusals *strict.Collector) {
	if key, problem := r.refusal(); problem != "" {
		refusals.Refuse(path+"."+key, problem)
	}
}

// refusal gives the key of the reference's JSON whose value is wrong, and its problem; an empty problem for none.
func (r Ref) refusal() (key string, problem strict.Problem) {
	switch r.Type {
	case RefEvent, RefBlob, RefKey:
		if !isLowercaseHex64(r.Value) {
			return "value", nostr.NotLowercaseHex
		}
	case RefAddress:
		if _, err := nostr.ParseAddress(r.Value); err != nil {
			if problem, isProblem := errors.AsType[strict.Problem](err); isProblem {
				return "value", problem
			}
			return "value", nostr.NotAnAddress
		}
	default:
		return "type", UnknownRefType
	}
	return "", ""
}

// checkName records at path that name isn't given, or isn't a name.
func checkName(path, name string, refusals *strict.Collector) {
	switch {
	case name == "":
		refusals.Refuse(path, nostr.NoValue)
	case !isReference(name, ""):
		refusals.Refuse(path, BadName)
	}
}

// isReference reports whether rule and field are as a reason's brackets give them: rule a rule's name, and field,
// unless it's empty, a field's. nostr.Reason owns that grammar; this asks it.
func isReference(rule, field string) bool {
	return nostr.Reason{Code: nostr.CodeRestricted, Words: "held", Rule: rule, Field: field}.Validate() == nil
}

// isLowercaseHex64 reports whether text is 64 lowercase hex digits, as Nostr writes IDs, keys and hashes.
func isLowercaseHex64(text string) bool {
	if len(text) != 64 {
		return false
	}
	for _, c := range []byte(text) {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}
