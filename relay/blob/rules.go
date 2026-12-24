package blob

import (
	"io"
	"math"
	"mime"
	"slices"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Type is a type of blob a namespace can take, as the MIME type the server serves it with. The server sniffs it
// from the bytes, never from a header or a file name.
type Type string

// The types a namespace can take.
const (
	// JPEG is a JPEG image.
	JPEG Type = "image/jpeg"
	// PNG is a PNG image.
	PNG Type = "image/png"
	// Sealed is bytes the server can't read, such as a file sealed for the people it's sent to: it takes them as
	// they are and serves them as application/octet-stream.
	Sealed Type = "application/octet-stream"
)

// UnmarshalText reads a Type, and refuses any other text with BadType: HEIC and WebP among them.
func (t *Type) UnmarshalText(text []byte) error {
	if !Type(text).known() {
		return BadType
	}
	*t = Type(text)
	return nil
}

// known reports whether the type is one a namespace can take.
func (t Type) known() bool {
	return t.isImage() || t == Sealed
}

// isImage reports whether the type is an image's.
func (t Type) isImage() bool {
	return t == JPEG || t == PNG
}

// MetadataRule says what a namespace does with a blob's metadata. The types set it: images refuse metadata, and
// sealed bytes ignore it. Rules may say so, and rules that don't say mean their types' rule.
type MetadataRule string

// The metadata rules.
const (
	// RefuseMetadata refuses an image that carries metadata. It applies to images alone.
	RefuseMetadata MetadataRule = "refuse"
	// IgnoreMetadata takes sealed bytes without looking for metadata, which the server can't read in them. It
	// applies to Sealed alone.
	IgnoreMetadata MetadataRule = "ignore"
)

// UnmarshalText reads a MetadataRule, and refuses any other text with BadMetadataRule.
func (m *MetadataRule) UnmarshalText(text []byte) error {
	switch rule := MetadataRule(text); rule {
	case RefuseMetadata, IgnoreMetadata:
		*m = rule
		return nil
	}
	return BadMetadataRule
}

// What Validate refuses rules with. Each says what the value must be, never what it was.
const (
	// BadType is text that isn't a Type.
	BadType strict.Problem = "not a type the server takes: image/jpeg, image/png or application/octet-stream"
	// NoTypes is rules that take no type.
	NoTypes strict.Problem = "no types: image/jpeg and image/png, or application/octet-stream"
	// TypeTwice is a type given twice.
	TypeTwice strict.Problem = "a type given twice"
	// ImagesAndSealed is rules that take images and sealed bytes together. A namespace takes one or the other, so an
	// image can't come in unchecked as sealed bytes.
	ImagesAndSealed strict.Problem = "images and application/octet-stream together: a namespace takes one or the other"
	// NotAboveZero is a bound of zero or below, where the rules need one.
	NotAboveZero strict.Problem = "not above zero"
	// ImageBoundForSealed is a bound on an image's pixels or sides in rules that take sealed bytes, which have none.
	ImageBoundForSealed strict.Problem = "a bound on images, which application/octet-stream doesn't have"
	// BadMetadataRule is text that isn't a MetadataRule.
	BadMetadataRule strict.Problem = `not a metadata rule: "refuse" or "ignore"`
	// MetadataIgnoredForImages is images whose rules ignore metadata: only sealed bytes, which can't be read, may.
	MetadataIgnoredForImages strict.Problem = `"ignore" is for application/octet-stream alone: images refuse metadata`
	// MetadataReadForSealed is sealed bytes whose rules say "refuse": the server never reads them, so it can't refuse
	// their metadata.
	MetadataReadForSealed strict.Problem = `application/octet-stream is never read: its metadata rule is "ignore"`
)

// Rules are what a namespace's blobs must be: the part of its profile the server checks each upload against.
// Validate says whether the rules are whole; Accept checks a blob against them.
type Rules struct {
	// Types are the types the namespace takes: JPEG, PNG or both, or Sealed alone.
	Types []Type `json:"types"`
	// MaxBytes is the largest blob the namespace takes, in bytes.
	MaxBytes config.Size `json:"maxBytes"`
	// MaxPixels is the most pixels an image may have, its width times its height. Images only.
	MaxPixels int64 `json:"maxPixels"`
	// MaxSide is the longest an image's width or height may be, in pixels. Images only.
	MaxSide int64 `json:"maxSide"`
	// Metadata is what the namespace does with metadata: images refuse it, and sealed bytes ignore it. Unset, it is
	// the types' rule.
	Metadata MetadataRule `json:"metadata"`
}

// Validate reports whether the rules are whole: types that are images or Sealed alone, each once, a MaxBytes, for
// images a MaxPixels and a MaxSide, and no Metadata rule but the types': "ignore" for Sealed, "refuse" for images.
// Its error is a strict.Errors, with paths into the rules as a JSON document, giving every refusal at once within the
// bounds a strict.Collector keeps.
func (r Rules) Validate() error {
	var refusals strict.Collector
	switch {
	case len(r.Types) == 0:
		refusals.Refuse("$.types", NoTypes)
	case slices.Contains(r.Types, Sealed) && slices.ContainsFunc(r.Types, Type.isImage):
		refusals.Refuse("$.types", ImagesAndSealed)
	}
	for index, typ := range r.Types {
		if refusals.IsFull() {
			break
		}
		path := "$.types[" + strconv.Itoa(index) + "]"
		if !typ.known() {
			refusals.Refuse(path, BadType)
		} else if slices.Index(r.Types, typ) < index {
			refusals.Refuse(path, TypeTwice)
		}
	}
	if r.MaxBytes <= 0 {
		refusals.Refuse("$.maxBytes", NotAboveZero)
	}
	if r.sealed() {
		if r.MaxPixels != 0 {
			refusals.Refuse("$.maxPixels", ImageBoundForSealed)
		}
		if r.MaxSide != 0 {
			refusals.Refuse("$.maxSide", ImageBoundForSealed)
		}
	} else {
		if r.MaxPixels <= 0 {
			refusals.Refuse("$.maxPixels", NotAboveZero)
		}
		if r.MaxSide <= 0 {
			refusals.Refuse("$.maxSide", NotAboveZero)
		}
	}
	switch {
	case r.Metadata != "" && r.Metadata != RefuseMetadata && r.Metadata != IgnoreMetadata:
		refusals.Refuse("$.metadata", BadMetadataRule)
	case r.sealed() && r.Metadata == RefuseMetadata:
		refusals.Refuse("$.metadata", MetadataReadForSealed)
	case !r.sealed() && r.Metadata == IgnoreMetadata:
		refusals.Refuse("$.metadata", MetadataIgnoredForImages)
	}
	return refusals.Err()
}

// Accept reads a blob from the reader and says what type it is, or why the namespace refuses it.
//
// It reads at most MaxBytes and one byte more, so a larger blob is refused without being read to its end. Sealed
// bytes are counted and taken unread, metadata and all. An image is held in memory to be checked, the cheap checks
// first: its type is sniffed from its bytes; its structure is walked from its start to its end, refusing metadata
// on the way, anything after its end, and a JPEG of more scans than a picture needs; its size is read, and checked
// against MaxSide and MaxPixels, before any of its pixels are decoded; and then it's decoded whole, so a truncated
// or broken image is refused, as is a PNG with bytes in its IDAT chunks after its compressed picture ends.
//
// The checks see a format's structure, not inside the data that draws the picture: bytes between a JPEG scan's
// entropy-coded data and the marker after it, which decoders skip, the contents of an ICC profile, and pixels
// chosen to spell another file all pass. So bytes Accept takes may still read as another type to a reader that
// guesses one: serve each blob with the Type Accept gives as its Content-Type, and with
// X-Content-Type-Options: nosniff.
//
// The error is a Reason when the blob is refused, a strict.Errors when the rules aren't whole (see Validate), and
// the reader's own error when reading fails. To hash the bytes as they're read, give Accept the reader through
// io.TeeReader and a Hasher.
func (r Rules) Accept(from io.Reader) (Type, error) {
	if err := r.Validate(); err != nil {
		return "", err
	}
	limit := int64(r.MaxBytes)
	if limit < math.MaxInt64 {
		limit++
	}
	limited := io.LimitReader(from, limit)
	if r.sealed() {
		count, err := io.Copy(io.Discard, limited)
		if err != nil {
			return "", err
		}
		if err := r.checkSize(count); err != nil {
			return "", err
		}
		return Sealed, nil
	}
	data, err := io.ReadAll(limited)
	if err != nil {
		return "", err
	}
	if err := r.checkSize(int64(len(data))); err != nil {
		return "", err
	}
	return r.checkImage(data)
}

// Preflight says whether the rules would take a blob of size bytes, declared as the type declared, before any of
// its bytes arrive: what a server answers a preflight with, or an upload's declared length before reading its body.
// It refuses Empty and TooLarge as Accept would, and, for rules that take images, WrongType for a declared type
// that isn't one of Types, its parameters and letter case aside. A declaration of no type passes, and sealed bytes
// pass whatever type they declare, as Accept takes them unread.
//
// A declaration is the uploader's word: Accept still checks the bytes that arrive. The error is a Reason when the
// declaration is refused, and a strict.Errors when the rules aren't whole (see Validate).
func (r Rules) Preflight(size int64, declared string) error {
	if err := r.Validate(); err != nil {
		return err
	}
	if err := r.checkSize(size); err != nil {
		return err
	}
	if declared == "" || r.sealed() {
		return nil
	}
	mediaType, _, err := mime.ParseMediaType(declared)
	if err != nil || !slices.Contains(r.Types, Type(mediaType)) {
		return WrongType
	}
	return nil
}

// checkSize refuses a blob of no bytes, or of more than MaxBytes.
func (r Rules) checkSize(count int64) error {
	switch {
	case count == 0:
		return Empty
	case count > int64(r.MaxBytes):
		return TooLarge
	}
	return nil
}

// sealed reports whether the rules take sealed bytes and no image. Rules that take both, which Validate refuses,
// are checked as rules for images.
func (r Rules) sealed() bool {
	return slices.Contains(r.Types, Sealed) && !slices.ContainsFunc(r.Types, Type.isImage)
}
