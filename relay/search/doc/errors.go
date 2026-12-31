package doc

import "github.com/noidme-git/NamusKit/relay/strict"

// Reason is why a Builder skipped an event: a word a program counts skipped events under, such as "malformed".
type Reason string

// The reasons a Builder skips an event.
const (
	// OtherKind is an event of a kind the Spec doesn't search.
	OtherKind Reason = "kind"
	// Malformed is bytes that aren't an event as nostr.ParseEvent reads one, a listing nip99 finds malformed in any
	// field, or one whose expiration isn't one date (NIP-40).
	Malformed Reason = "malformed"
)

// Reasons lists every Reason, so a program can name a counter for each before it counts.
func Reasons() []Reason {
	return []Reason{OtherKind, Malformed}
}

// Skip is an event a Builder made no document of, and why. Its text names fields, never what they hold.
type Skip struct {
	// Reason is why.
	Reason Reason
	// Err is what the reader found: ParseEvent's strict.Errors, which give each refused key by its path, a
	// nip99.Errors, which names each malformed field, or nostr.BadExpiration; nil for OtherKind.
	Err error
}

// Error renders the reason, and the fields Err names.
func (s Skip) Error() string {
	if s.Err == nil {
		return "doc: skipped: " + string(s.Reason)
	}
	return "doc: skipped: " + string(s.Reason) + ": " + s.Err.Error()
}

// Unwrap gives Err.
func (s Skip) Unwrap() error {
	return s.Err
}

// What NewBuilder refuses a Spec with, each at its JSON path in the Spec, as a search profile gives it. None repeats
// a value.
const (
	// NoKinds is a Spec with no kinds.
	NoKinds strict.Problem = "no kinds"
	// NotAddressable is a kind that isn't addressable: no listing is of it (NIP-01, NIP-99).
	NotAddressable strict.Problem = "a kind that isn't addressable"
	// Repeated is a kind or a status given twice.
	Repeated strict.Problem = "given twice"
	// NotAStatus is a status no listing gives (nip99.ValidStatus).
	NotAStatus strict.Problem = "not a status a listing gives"
)

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// What NewBuilder refuses a program's arguments with.
const (
	// ErrNamespace is no label namespace.
	ErrNamespace Error = "doc: no label namespace"
	// ErrWordKeys is no key function.
	ErrWordKeys Error = "doc: no key function"
)
