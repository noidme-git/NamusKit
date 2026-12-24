package bloblife

// Reason is why a server refuses a request about a blob. Its value is a stable id, which a client maps to its own
// words, and Words gives the server's. It is an error, so a decision returns one as it is and errors.Is finds it.
type Reason string

// The reasons a request is refused.
const (
	// Banned is an upload of a hash the relay's ban list bans. The server answers it with 403 Forbidden.
	Banned Reason = "blob.banned"
	// BannedKey is a request by a key the relay's ban list bans, which is refused everywhere: an upload by the key
	// the request's auth proved, or a report its signature proves the key sent. The server answers it with 403
	// Forbidden.
	BannedKey Reason = "blob.key.banned"
	// OwnersFull is an upload by a new uploader of a blob that has as many owners as its policy keeps. The server
	// answers it with 403 Forbidden.
	OwnersFull Reason = "blob.owners"
	// NotOwner is a delete by a key that doesn't own the blob.
	NotOwner Reason = "blob.owner"
	// NoReports is a report to a namespace whose policy takes none. The server answers it with 404 Not Found.
	NoReports Reason = "blob.reports"
	// BadReport is a body that isn't a report of blobs a server takes (BUD-09), as Lifecycle.Report says. The server
	// answers it with 400 Bad Request.
	BadReport Reason = "blob.report"
	// NotHeld is a report of blobs the server holds none of. The server answers it with 404 Not Found.
	NotHeld Reason = "blob.unknown"
)

// Words are the server's words for the reason, in English, for the X-Reason header.
func (r Reason) Words() string {
	switch r {
	case Banned:
		return "this blob is banned on this server"
	case BannedKey:
		return "this key is banned on this server"
	case OwnersFull:
		return "this blob has as many owners as this server keeps"
	case NotOwner:
		return "only an owner of this blob deletes it"
	case NoReports:
		return "this server takes no reports"
	case BadReport:
		return "this isn't a signed report naming blobs that this server takes"
	case NotHeld:
		return "this server holds none of the blobs the report names"
	}
	return "the request is refused"
}

// Error renders the reason as X-Reason carries it: its words, a space and its id in brackets, as package blob's
// reasons are, so a client reads the id from the end. It names neither the blob nor the key.
func (r Reason) Error() string {
	return r.Words() + " [" + string(r) + "]"
}

// Error is a request a Lifecycle can't decide on, as when it's made with options that break their rules: a fault of
// the server's, never of the client's.
type Error string

// Error renders the fault.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrOptions is a Lifecycle's options that break their rules.
	ErrOptions Error = "bloblife: options that break their rules"
	// ErrInput is a decision asked with values the server should never give it, such as a key that isn't 64
	// lowercase hex digits, or a record of another blob.
	ErrInput Error = "bloblife: values the server should never give"
	// ErrDecision is a moderator's decision a blob doesn't take.
	ErrDecision Error = "bloblife: a decision the blob doesn't take"
	// ErrVerdict is a classifier's verdict with no state.
	ErrVerdict Error = "bloblife: a verdict with no state"
)
