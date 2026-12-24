package bans

import (
	"net/netip"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Subject is what an entry bans, as its line names it.
type Subject string

// The subjects an entry bans.
const (
	// Key is a public key, as 64 lowercase hex digits: its events, its logins and its pushes are refused everywhere.
	Key Subject = "key"
	// Network is a network, as a CIDR prefix with no host bits, written as net/netip writes it: an IPv4 address in
	// it, or an IPv6 one, is refused. Networks are entered by hand, and rarely.
	Network Subject = "network"
	// Address is an address, kind:pubkey:d, as package nostr writes it: every version of the event at it is refused.
	Address Subject = "address"
	// Event is one event, by its ID, as 64 lowercase hex digits; an event held for review that a moderator refused
	// is banned so.
	Event Subject = "event"
	// Hash is a blob, by its SHA-256, as 64 lowercase hex digits.
	Hash Subject = "hash"
	// Vanished is a key that asked to vanish (NIP-62), as 64 lowercase hex digits: its events dated before the
	// entry's At are refused, so a deleted event isn't taken back. Its later events aren't.
	Vanished Subject = "vanished"
	// Device is a device, by the keyed hash DeviceValue gives, as 64 lowercase hex digits, never by the ID it gives.
	Device Subject = "device"
	// Held is an event held for review, by its ID, as 64 lowercase hex digits: it isn't served until a moderator
	// lifts the hold or bans the event.
	Held Subject = "held"
)

// Entry is one decision on a ban list: a ban of one value of one subject, or, when it lifts, the end of the ban
// before it. Times are whole seconds, as a line keeps them.
type Entry struct {
	// Subject is what the entry bans.
	Subject Subject
	// Value is the one value of Subject it bans, written as its subject says.
	Value string
	// Lift says the entry undoes the ban of its value before it, rather than banning it.
	Lift bool
	// Why is the reason id: lowercase letters, digits, "." and "-", as a refusal's rule is (package nostr), at most
	// 64 bytes.
	Why string
	// Ticket names the case the decision was made on: letters, digits, ".", "_" and "-", at most 64 bytes.
	Ticket string
	// At is when the entry was made; for a vanished key, when it vanished.
	At time.Time
	// Until is when a ban lapses; zero for one that doesn't. A lift has none.
	Until time.Time
}

// Error is a refusal of an entry's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrSubject is a subject the list doesn't have.
	ErrSubject Error = "bans: a subject the list doesn't have"
	// ErrValue is a value its subject doesn't take, or doesn't write that way.
	ErrValue Error = "bans: a value its subject doesn't take"
	// ErrWhy is a why that isn't a reason id.
	ErrWhy Error = "bans: a why that isn't a reason id"
	// ErrTicket is a ticket that isn't a ticket's name.
	ErrTicket Error = "bans: a ticket that isn't a ticket's name"
	// ErrAt is an at that isn't a time after 1970 began, in seconds that every JSON reader holds exactly.
	ErrAt Error = "bans: an at that isn't a time"
	// ErrUntil is an until that isn't after its at, or is beyond the times an at may give, or one on a lift.
	ErrUntil Error = "bans: an until that isn't after its at, or one on a lift"
)

// The longest why and ticket, in bytes.
const (
	longestWhy    = 64
	longestTicket = 64
)

// latestSecond is 2^53 − 1, the latest second a line gives, the largest integer every JSON reader holds exactly.
const latestSecond = 1<<53 - 1

// check returns the refusal of the first of e's fields that breaks its rule, or nil.
func (e Entry) check() error {
	switch {
	case !e.Subject.takes(e.Value):
		if !e.Subject.isKnown() {
			return ErrSubject
		}
		return ErrValue
	case !IsReasonID(e.Why):
		return ErrWhy
	case !IsTicket(e.Ticket):
		return ErrTicket
	case e.At.Unix() < 1 || e.At.Unix() > latestSecond:
		return ErrAt
	case e.Until.IsZero():
		return nil
	case e.Lift || e.Until.Unix() <= e.At.Unix() || e.Until.Unix() > latestSecond:
		return ErrUntil
	}
	return nil
}

// inForce reports whether e bans its value at now: it isn't a lift, and hasn't lapsed.
func (e Entry) inForce(now time.Time) bool {
	return !e.Lift && (e.Until.IsZero() || now.Before(e.Until))
}

// isKnown reports whether s is a subject the list has.
func (s Subject) isKnown() bool {
	switch s {
	case Key, Network, Address, Event, Hash, Vanished, Device, Held:
		return true
	}
	return false
}

// takes reports whether value is one of s's values, written as s writes them, so each value has one text and a lift
// finds the ban it undoes.
func (s Subject) takes(value string) bool {
	switch s {
	case Key, Event, Hash, Vanished, Device, Held:
		return isLowercaseHex64(value)
	case Network:
		prefix, err := netip.ParsePrefix(value)
		return err == nil && prefix == prefix.Masked() && !prefix.Addr().Is4In6() && prefix.String() == value
	case Address:
		address, err := nostr.ParseAddress(value)
		return err == nil && utf8.ValidString(value) && address.String() == value
	}
	return false
}

// isLowercaseHex64 reports whether text is 64 lowercase hex digits: a key, an ID or a SHA-256.
func isLowercaseHex64(text string) bool {
	return len(text) == 64 && strings.Trim(text, "0123456789abcdef") == ""
}

// IsReasonID reports whether text is a reason id, as an entry's Why is: a rule a refusal names, as package nostr reads
// one (lowercase letters, digits, "." and "-"), from 1 to 64 bytes. A part that names a reason beside the list, such as
// a ticket's, names it so.
func IsReasonID(text string) bool {
	reason := nostr.Reason{Code: nostr.CodeBlocked, Words: "banned", Rule: text}
	return text != "" && len(text) <= longestWhy && reason.Validate() == nil
}

// IsTicket reports whether text names a ticket, as an entry's Ticket does: letters, digits, ".", "_" and "-", from 1 to
// 64 bytes. A part that names a ticket beside the list, such as a hold on what a case needs, names it so.
func IsTicket(text string) bool {
	const characters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"
	return text != "" && len(text) <= longestTicket && strings.Trim(text, characters) == ""
}
