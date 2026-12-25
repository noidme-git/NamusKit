package query

// Error is a refusal of this package's. None repeats the value it refuses, which may be a person's query text.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrWordKeys is a parser with no WordKeys: NewParser given nil, or the zero Parser.
	ErrWordKeys Error = "query: no word keys"
	// ErrLimits is limits no query can keep: a count below zero, or cell lengths outside 1 to 12 or the shortest over
	// the longest.
	ErrLimits Error = "query: limits no query can keep"
	// ErrTooManyWords is a search text with more words than the limits allow, its phrases' words among them.
	ErrTooManyWords Error = "query: more words than the limit"
	// ErrTooManyExtensions is a search text with more key:value extensions than the limits allow.
	ErrTooManyExtensions Error = "query: more extensions than the limit"
	// ErrValue is an extension given a value it doesn't read.
	ErrValue Error = "query: a value the extension doesn't read"
	// ErrTwice is an extension that takes one value given twice, or a spec's name given twice.
	ErrTwice Error = "query: given twice"
	// ErrNeedsNear is an extension that needs near:, within: or sort:near, in a search text without it.
	ErrNeedsNear Error = "query: needs near:"
	// ErrTooWide is a circle that more cells than the limit cover even at the shortest length.
	ErrTooWide Error = "query: a circle wider than the cell limit covers"
	// ErrCursor is text that isn't a cursor's, or a cursor Encode can't write.
	ErrCursor Error = "query: not a cursor"
)

// ExtensionError is an extension Parse refuses: its key, one Parse reads, and why, as one of this package's errors
// (errors.Is finds it). It never holds the extension's value, which is a person's query text.
type ExtensionError struct {
	// Key is the extension's key, such as "price".
	Key string
	// Err is why it's refused, such as ErrValue.
	Err error
}

// Error renders the refusal with the extension's key, as in "query: given twice (sort:)".
func (e ExtensionError) Error() string {
	reason := "query: refused"
	if e.Err != nil {
		reason = e.Err.Error()
	}
	return reason + " (" + e.Key + ":)"
}

// Unwrap gives why the extension is refused.
func (e ExtensionError) Unwrap() error {
	return e.Err
}
