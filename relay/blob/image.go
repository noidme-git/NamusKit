package blob

import (
	"bytes"
	"compress/zlib"
	"encoding/binary"
	"hash/crc32"
	"image"
	"image/jpeg"
	"image/png"
	"io"
	"slices"
)

// The first bytes of each image type the server reads: a JPEG's SOI marker and the 0xFF of the marker after it,
// and PNG's signature.
const (
	jpegStart    = "\xff\xd8\xff"
	pngSignature = "\x89PNG\r\n\x1a\n"
)

// sniff names the image type a blob's first bytes give, or "" when they give none the server reads.
func sniff(data []byte) Type {
	switch {
	case bytes.HasPrefix(data, []byte(jpegStart)):
		return JPEG
	case bytes.HasPrefix(data, []byte(pngSignature)):
		return PNG
	}
	return ""
}

// layout is what walking an image's structure finds: where the image ends, whether it holds anything the server
// doesn't keep, and how many scans a JPEG has.
type layout struct {
	end   int
	extra bool
	scans int
}

// maxScans is the most scans a JPEG may have. A progressive JPEG has about ten, and each scan makes the decoder pass
// over the whole picture again, so a small file of many empty scans would cost as much as thousands of pictures.
const maxScans = 100

// format is how the server reads one image type: walking its structure, reading its size, and decoding it whole,
// which refuses an image that doesn't decode, or holds bytes past the end of its compressed picture, with a Reason.
type format struct {
	walk         func(data []byte) (layout, bool)
	decodeConfig func(io.Reader) (image.Config, error)
	decode       func(data []byte) error
}

// formatOf is the format of an image type.
func formatOf(typ Type) format {
	if typ == PNG {
		return format{walkPNG, png.DecodeConfig, decodePNG}
	}
	return format{walkJPEG, jpeg.DecodeConfig, decodeJPEG}
}

// checkImage checks an image's bytes against the rules, the cheap checks first. The size comes from the image's
// header before any pixel is decoded, so a small file that would decode to gigabytes is refused unread.
func (r Rules) checkImage(data []byte) (Type, error) {
	typ := sniff(data)
	if typ == "" || !slices.Contains(r.Types, typ) {
		return "", WrongType
	}
	codec := formatOf(typ)
	shape, ok := codec.walk(data)
	if !ok {
		return "", Corrupt
	}
	if shape.extra {
		return "", WithMetadata
	}
	if shape.end < len(data) {
		return "", Trailing
	}
	if shape.scans > maxScans {
		return "", TooManyScans
	}
	size, err := codec.decodeConfig(bytes.NewReader(data))
	if err != nil || size.Width <= 0 || size.Height <= 0 {
		return "", Corrupt
	}
	if int64(max(size.Width, size.Height)) > r.MaxSide {
		return "", SideTooLong
	}
	if int64(size.Width)*int64(size.Height) > r.MaxPixels {
		return "", TooManyPixels
	}
	if err := codec.decode(data); err != nil {
		return "", err
	}
	return typ, nil
}

// decodeJPEG decodes a JPEG whole, and refuses one that doesn't decode with Corrupt.
func decodeJPEG(data []byte) error {
	if _, err := jpeg.Decode(bytes.NewReader(data)); err != nil {
		return Corrupt
	}
	return nil
}

// decodePNG decodes a walked PNG whole, and refuses one that doesn't decode with Corrupt. Then it inflates the PNG's
// compressed picture, its IDAT chunks' data one after another, to the zlib stream's end, and refuses bytes after
// that end with Trailing: Go's decoder stops reading there and skips the IDAT chunks that follow, so a second file
// could hide in them. The decode bounds the inflating: the stream it read holds the picture's rows and no more.
func decodePNG(data []byte) error {
	if _, err := png.Decode(bytes.NewReader(data)); err != nil {
		return Corrupt
	}
	// A bytes.Reader is an io.ByteReader, so inflating reads no byte past the stream's end.
	compressed := bytes.NewReader(pictureOf(data))
	rows, err := zlib.NewReader(compressed)
	if err != nil {
		return Corrupt
	}
	if _, err := io.Copy(io.Discard, rows); err != nil {
		return Corrupt
	}
	if compressed.Len() > 0 {
		return Trailing
	}
	return nil
}

// The JPEG marker codes the walk tells apart.
const (
	markerSOI  = 0xD8 // the start of the image
	markerEOI  = 0xD9 // the end of the image
	markerSOS  = 0xDA // the start of a scan, followed by entropy-coded data
	markerTEM  = 0x01 // a marker with no length
	markerRST0 = 0xD0 // the first restart marker, with no length
	markerRST7 = 0xD7 // the last restart marker
)

// The JPEG markers of the application segments and the comment.
const (
	markerAPP0  = 0xE0 // JFIF without a thumbnail, kept; JFXX and anything else, refused
	markerAPP2  = 0xE2 // an ICC profile, kept; FlashPix and MPF, refused
	markerAPP14 = 0xEE // Adobe's colour transform, kept; anything else, refused
	markerAPP15 = 0xEF
	markerCOM   = 0xFE
)

// The application segments' payloads the server keeps. JFIF's is its identifier, its version, its density's units,
// its density across and down, and its thumbnail's width and height, both 0: the thumbnail's pixels would follow.
// Adobe's is its identifier, its version, two words of flags and its colour transform.
const (
	jfifIdentifier  = "JFIF\x00"
	jfifLength      = 14
	adobeIdentifier = "Adobe"
	adobeLength     = 12
)

// walkJPEG walks a JPEG from its SOI marker to its EOI marker, segment by segment and through the entropy-coded
// data after each scan's header, and finds where the image ends and whether a segment the server doesn't keep
// (see keptSegment) is on the way. It reports false for a JPEG that breaks off, or that breaks the format's
// structure on the way.
func walkJPEG(data []byte) (layout, bool) {
	if !bytes.HasPrefix(data, []byte(jpegStart[:2])) {
		return layout{}, false
	}
	var found layout
	at := 2
	for {
		// A marker is 0xFF and a code, after any number of 0xFF bytes that fill.
		if at >= len(data) || data[at] != 0xFF {
			return layout{}, false
		}
		for at < len(data) && data[at] == 0xFF {
			at++
		}
		if at >= len(data) {
			return layout{}, false
		}
		code := data[at]
		at++
		switch {
		case code == markerEOI:
			found.end = at
			return found, true
		case code == 0x00 || code == markerSOI:
			return layout{}, false
		case code == markerTEM || code >= markerRST0 && code <= markerRST7:
			continue
		}
		if at+2 > len(data) {
			return layout{}, false
		}
		length := int(binary.BigEndian.Uint16(data[at:]))
		if length < 2 || at+length > len(data) {
			return layout{}, false
		}
		if !keptSegment(code, data[at+2:at+length]) {
			found.extra = true
		}
		at += length
		if code == markerSOS {
			found.scans++
			var ok bool
			if at, ok = skipEntropyData(data, at); !ok {
				return layout{}, false
			}
		}
	}
}

// keptSegment reports whether the server keeps a JPEG segment with the code and payload given: every segment that
// draws the picture, and of the application segments and the comment only an APP0 that is JFIF's fields and no
// thumbnail, an APP2 that holds an ICC profile, and an APP14 that is Adobe's colour transform and nothing more.
// APP1 (Exif and XMP), APP13 (IPTC) and COM are metadata, a thumbnail is a second picture, which may carry its own,
// and every other payload of an application segment may carry anything: a page or an archive, as a polyglot hides.
func keptSegment(code byte, payload []byte) bool {
	switch {
	case code == markerAPP0:
		return len(payload) == jfifLength && bytes.HasPrefix(payload, []byte(jfifIdentifier)) &&
			payload[12] == 0 && payload[13] == 0
	case code == markerAPP14:
		return len(payload) == adobeLength && bytes.HasPrefix(payload, []byte(adobeIdentifier))
	case code == markerAPP2:
		return bytes.HasPrefix(payload, []byte("ICC_PROFILE\x00"))
	case code >= markerAPP0 && code <= markerAPP15 || code == markerCOM:
		return false
	}
	return true
}

// skipEntropyData finds the marker that ends a scan's entropy-coded data, which starts at at. In that data, 0xFF is
// followed by 0x00, a stuffed byte, or by a restart marker; any other code after 0xFF starts the next marker.
func skipEntropyData(data []byte, at int) (int, bool) {
	for {
		next := bytes.IndexByte(data[at:], 0xFF)
		if next < 0 || at+next+1 >= len(data) {
			return 0, false
		}
		at += next
		if code := data[at+1]; code != 0x00 && (code < markerRST0 || code > markerRST7) {
			return at, true
		}
		at += 2
	}
}

// walkPNG walks a PNG from its signature to its IEND chunk, chunk by chunk, checking each chunk's CRC, and finds
// where the image ends and whether a chunk the server doesn't keep (see keptChunk) is on the way. It reports false
// for a PNG that breaks off, or that breaks the format's structure on the way.
func walkPNG(data []byte) (layout, bool) {
	if !bytes.HasPrefix(data, []byte(pngSignature)) {
		return layout{}, false
	}
	var found layout
	at := len(pngSignature)
	for first := true; ; first = false {
		end, ok := chunkEnd(data, at)
		if !ok {
			return layout{}, false
		}
		kind := data[at+4 : at+8]
		if crc32.ChecksumIEEE(data[at+4:end-4]) != binary.BigEndian.Uint32(data[end-4:]) || !isChunkType(kind) ||
			first != (string(kind) == "IHDR") {
			return layout{}, false
		}
		if string(kind) == "IEND" {
			found.end = end
			return found, true
		}
		if !keptChunk(string(kind)) {
			found.extra = true
		}
		at = end
	}
}

// chunkEnd finds where the PNG chunk that starts at at ends. A chunk is its data's length, its type, its data and a
// CRC of its type and data. It reports false for a chunk that breaks off.
func chunkEnd(data []byte, at int) (int, bool) {
	if at+12 > len(data) {
		return 0, false
	}
	length := binary.BigEndian.Uint32(data[at:])
	if length > 1<<31-1 || uint64(length) > uint64(len(data)-at-12) {
		return 0, false
	}
	return at + 12 + int(length), true
}

// pictureOf is a PNG's compressed picture: the data of its IDAT chunks, one after another, as far as the chunks go.
func pictureOf(data []byte) []byte {
	var picture []byte
	for at := len(pngSignature); ; {
		end, ok := chunkEnd(data, at)
		if !ok {
			return picture
		}
		if string(data[at+4:at+8]) == "IDAT" {
			picture = append(picture, data[at+8:end-4]...)
		}
		at = end
	}
}

// keptChunk reports whether the server keeps a PNG chunk of the type given: the critical chunks, and the ancillary
// ones that say how to show the picture's colours, transparency and density. eXIf, tEXt, zTXt, iTXt and tIME are
// metadata, and every other chunk, an animation's and private ones among them, may carry anything.
func keptChunk(kind string) bool {
	switch kind {
	case "IHDR", "PLTE", "IDAT", "IEND", "tRNS", "cHRM", "gAMA", "iCCP", "sBIT", "sRGB", "cICP", "mDCV", "cLLI",
		"bKGD", "pHYs":
		return true
	}
	return false
}

// isChunkType reports whether a chunk's type is four ASCII letters, as PNG requires.
func isChunkType(kind []byte) bool {
	for _, c := range kind {
		if (c < 'A' || c > 'Z') && (c < 'a' || c > 'z') {
			return false
		}
	}
	return true
}
