package index

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// The refusals of this package.
const (
	// ErrClock is New given no clock.
	ErrClock Error = "index: no clock"
	// ErrLimits is New given limits an index can't keep: one below 1, as when a profile leaves it out.
	ErrLimits Error = "index: limits an index can't keep"
	// ErrNotDeletion is Delete given an event that isn't a request to delete events (NIP-09, kind 5).
	ErrNotDeletion Error = "index: not a request to delete events"
)
