package blob

// Reason is why a blob, or a request for one, is refused. Its value is a stable id, which a client maps to its own
// words, and Words gives the server's. It is an error, so a check returns one as it is and errors.As finds it.
type Reason string

// The reasons a blob is refused.
const (
	// Empty is a blob with no bytes.
	Empty Reason = "blob.empty"
	// TooLarge is a blob larger than its namespace's maxBytes.
	TooLarge Reason = "blob.size"
	// WrongType is a blob whose bytes aren't a type its namespace takes, whatever the request calls it: HEIC and
	// WebP, say, where the namespace takes JPEG. Before the bytes arrive, it's a blob declared as such a type (see
	// Rules.Preflight).
	WrongType Reason = "blob.type"
	// Corrupt is an image that doesn't decode, a truncated one among them.
	Corrupt Reason = "blob.corrupt"
	// Trailing is an image with bytes after its end, where a second file, such as an archive or a page, may hide:
	// after a JPEG's EOI marker or a PNG's IEND chunk, or in a PNG's IDAT chunks after its compressed picture ends.
	// Bytes inside the data that draws the picture are past what the checks see (see Rules.Accept).
	Trailing Reason = "blob.trailing"
	// SideTooLong is an image wider or taller than its namespace's maxSide.
	SideTooLong Reason = "blob.side"
	// TooManyPixels is an image with more pixels than its namespace's maxPixels, such as a small file that would
	// decode to gigabytes.
	TooManyPixels Reason = "blob.pixels"
	// TooManyScans is a JPEG with more scans than any picture needs, each of which would make the decoder pass over
	// the whole picture again.
	TooManyScans Reason = "blob.scans"
	// WithMetadata is an image that carries metadata, or other data beside its picture and its colours: Exif, XMP,
	// IPTC, a comment, text or a time. A blob's address is its hash, so the server can't strip it and keep the
	// address: the uploader strips it first.
	WithMetadata Reason = "blob.metadata"
	// AuthMismatch is an upload whose auth event is for other blobs: none of its x tags is the blob's digest.
	AuthMismatch Reason = "blob.hash.auth"
	// HeaderMismatch is an upload whose X-SHA-256 header names another blob, or isn't a digest.
	HeaderMismatch Reason = "blob.hash.header"
	// UnknownHost is a request to a host no namespace answers on.
	UnknownHost Reason = "blob.host"
)

// Words are the server's words for the reason, in English, for the X-Reason header.
func (r Reason) Words() string {
	switch r {
	case Empty:
		return "the blob is empty"
	case TooLarge:
		return "the blob is larger than this server takes"
	case WrongType:
		return "the blob isn't a type this server takes"
	case Corrupt:
		return "the image doesn't decode"
	case Trailing:
		return "the image has data after its end"
	case SideTooLong:
		return "the image is wider or taller than this server takes"
	case TooManyPixels:
		return "the image has more pixels than this server takes"
	case TooManyScans:
		return "the image has more scans than this server decodes"
	case WithMetadata:
		return "the image carries metadata: remove it before uploading"
	case AuthMismatch:
		return "the authorization is for another blob"
	case HeaderMismatch:
		return "X-SHA-256 names another blob"
	case UnknownHost:
		return "this server keeps no blobs for this host"
	}
	return "the blob is refused"
}

// Error renders the reason as X-Reason carries it: its words, a space and its id in brackets. For the reasons here
// it is printable ASCII with no bracket in the words, so a client reads the id from the end and shows its own
// words: the server's words may change, and the id doesn't.
func (r Reason) Error() string {
	return r.Words() + " [" + string(r) + "]"
}
