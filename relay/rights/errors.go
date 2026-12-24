package rights

// Error is a refusal of this package's own. It names the rule, never the value.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// What this package refuses.
const (
	// ErrPeriod is a clock for data-rights requests that resolves them later than LongestPeriod after they open, or
	// not at all.
	ErrPeriod Error = "rights: a period past the longest, 90 days, or none: give the rights clock a resolveWithin " +
		"of 90 days at most"
)
