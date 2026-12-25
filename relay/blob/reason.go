package blob

// Reason is why a blob, or a request for one, is refused: a stable id, which a client maps to its own words. A server
// gives it as the rule of its X-Reason header, after words of its own. It is an error whose text is the id alone, so
// a check returns one as it is and errors.As finds it.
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

// Error is the reason's id.
func (r Reason) Error() string {
	return string(r)
}
