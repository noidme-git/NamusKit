package query

// Error is a refusal of this package's. None repeats the value it refuses, which may be a person's query text.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrLimits is limits no query can keep: a count below zero, or cell lengths outside 1 to 12 or the shortest over
	// the longest.
	ErrLimits Error = "query: limits no query can keep"
	// ErrTooWide is a circle that more cells than the limit cover even at the shortest length.
	ErrTooWide Error = "query: a circle wider than the cell limit covers"
	// ErrCursor is text that isn't a cursor's, or a cursor Encode can't write.
	ErrCursor Error = "query: not a cursor"
)
