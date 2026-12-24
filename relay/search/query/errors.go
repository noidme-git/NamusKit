package query

// Error is a refusal of this package's. None repeats the value it refuses, which may be a person's query text.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrCursor is text that isn't a cursor's, or a cursor Encode can't write.
	ErrCursor Error = "query: not a cursor"
)
