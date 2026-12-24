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
	// not at all: one given to Clocks, or one the case store opened a request's case on.
	ErrPeriod Error = "rights: a period past the longest, 90 days, or none: open the case store on the table " +
		"rights.Clocks makes, with a rights resolveWithin of 90 days at most"
	// ErrOptions is Options New refuses. The error it wraps says what's missing or wrong.
	ErrOptions Error = "rights: options refused"
	// ErrErasureOptions is ErasureOptions NewErasures refuses. The error it wraps says which.
	ErrErasureOptions Error = "rights: erasure options refused"
	// ErrTaken is a case under a request's ticket number that isn't the request's: one opened under an ID whose
	// ticket number is the request's.
	ErrTaken Error = "rights: another case holds the request's ticket number"
	// ErrCredential is a request for an export with no credential, or one that doesn't pass (NIP-98). The error it
	// wraps says which.
	ErrCredential Error = "rights: no credential the key signed for the request"
	// ErrNoExport is a path that names no export Export made.
	ErrNoExport Error = "rights: no such export"
	// ErrExpired is an export whose link has stopped working.
	ErrExpired Error = "rights: the export's link has expired"
	// ErrDamaged is an export the sealed store keeps that isn't one as Export keeps it. The error it wraps, when
	// there's one, says where.
	ErrDamaged Error = "rights: kept material that isn't an export"
)
