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
	// ErrPhoto is a photo given twice, or a blob's takedown naming another blob.
	ErrPhoto Error = "plans: a photo given twice, or a blob's takedown naming another blob"
	// ErrValue is an ID, a key or a hash that isn't 64 lowercase hex digits, or a link that isn't one.
	ErrValue Error = "plans: an ID, key or hash that isn't 64 lowercase hex digits, or a link that isn't one"
	// ErrModule is an instance's module this package doesn't know.
	ErrModule Error = "plans: an instance's module plans don't know"
	// ErrNamespace is a label namespace that isn't one, or labels on holds with no namespace.
	ErrNamespace Error = "plans: a label namespace that isn't one, or labels on holds with no namespace"
)
