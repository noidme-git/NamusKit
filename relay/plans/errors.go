package plans

// Error is a planner's refusal of what it was given. It names the rule, never the value.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// What a planner refuses.
const (
	// ErrNoID is a case with no ID, which its ticket number comes from.
	ErrNoID Error = "plans: a case with no ID, which its ticket number comes from"
	// ErrSubject is a case about no subject, or one whose value isn't of its type.
	ErrSubject Error = "plans: a case about no subject, or one whose value isn't of its type"
	// ErrWhy is a case whose reason isn't a reason id the ban list writes.
	ErrWhy Error = "plans: a case whose reason isn't a reason id the ban list writes"
	// ErrAuthor is an author who isn't a key, or isn't the subject's.
	ErrAuthor Error = "plans: an author who isn't a key, or isn't the subject's"
	// ErrAddress is an address that isn't one, or one given for a subject that isn't an event.
	ErrAddress Error = "plans: an address that isn't one, or one given for a subject that isn't an event"
	// ErrNoAuthor is a ban of an author whose key isn't known.
	ErrNoAuthor Error = "plans: a ban of an author whose key isn't known"
	// ErrPhoto is a photo given twice, or a blob's takedown naming another blob its hold didn't quarantine.
	ErrPhoto Error = "plans: a photo given twice, or a blob's takedown naming another blob it didn't quarantine"
	// ErrValue is an ID, a key or a hash that isn't 64 lowercase hex digits, or a link that isn't one.
	ErrValue Error = "plans: an ID, key or hash that isn't 64 lowercase hex digits, or a link that isn't one"
	// ErrModule is an instance's module this package doesn't know.
	ErrModule Error = "plans: an instance's module plans don't know"
	// ErrNamespace is a label namespace that isn't one, or labels on holds with no namespace.
	ErrNamespace Error = "plans: a label namespace that isn't one, or labels on holds with no namespace"
	// ErrRelay is a relay's link that isn't a ws or wss URL with a host and no user.
	ErrRelay Error = "plans: a relay's link that isn't a ws or wss URL with a host and no user"
	// ErrNotVanish is an event that isn't a request to vanish, kind 62.
	ErrNotVanish Error = "plans: an event that isn't a request to vanish, kind 62"
	// ErrUnsigned is a request whose ID isn't its hash, or whose key didn't sign it.
	ErrUnsigned Error = "plans: a request whose ID isn't its hash, or whose key didn't sign it"
	// ErrNotThisRelay is a request to vanish that names neither one of the instance's relays nor ALL_RELAYS.
	ErrNotThisRelay Error = "plans: a request to vanish that names neither this relay nor ALL_RELAYS"
	// ErrKeep is a case kept from a vanishing that's the vanishing's own, with no ID, about nothing, or about another
	// key's address or key.
	ErrKeep Error = "plans: a kept case that's the vanishing's own, with no ID, about nothing, or about another key's"
	// ErrNoEvents is a hold or an approval of no events.
	ErrNoEvents Error = "plans: a hold or an approval of no events"
	// ErrNoHoldStore is a hold or an approval on an instance that runs no write policy, which keeps the hold store.
	ErrNoHoldStore Error = "plans: a hold or an approval on an instance with no hold store"
	// ErrNoLink is a photo a takedown removes, given with no link, on an instance whose cache would go on serving it.
	ErrNoLink Error = "plans: a photo that goes with no link, behind a cache that would go on serving it"
	// ErrDate is a request to vanish dated where a plan can't hold it: before a second after 1970 began, or so late
	// that its vanished ban, a second after it, would be dated past 2^53 − 1 seconds.
	ErrDate Error = "plans: a request to vanish dated outside 1 to 2^53 − 2 seconds after 1970, which a plan holds"
)
