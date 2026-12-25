package index

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrClock is New given no clock.
const ErrClock Error = "index: no clock"
