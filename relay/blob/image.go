package blob

import (
	"bytes"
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

// layout is what walking an image's structure finds: where the image ends.
type layout struct {
	end int
}

// format is how the server reads one image type: walking its structure, reading its size, and decoding it whole.
type format struct {
	walk         func(data []byte) (layout, bool)
	decodeConfig func(io.Reader) (image.Config, error)
	decode       func(io.Reader) (image.Image, error)
}

// formatOf is the format of an image type.
func formatOf(typ Type) format {
	if typ == PNG {
		return format{walkPNG, png.DecodeConfig, png.Decode}
	}
	return format{walkJPEG, jpeg.DecodeConfig, jpeg.Decode}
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
	if shape.end < len(data) {
		return "", Trailing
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
	if _, err := codec.decode(bytes.NewReader(data)); err != nil {
		return "", Corrupt
	}
	return typ, nil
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

// walkJPEG walks a JPEG from its SOI marker to its EOI marker, segment by segment and through the entropy-coded
// data after each scan's header, and finds where the image ends. It reports false for a JPEG that breaks off, or
// that breaks the format's structure on the way.
func walkJPEG(data []byte) (layout, bool) {
	if !bytes.HasPrefix(data, []byte(jpegStart[:2])) {
		return layout{}, false
	}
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
			return layout{end: at}, true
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
		at += length
		if code == markerSOS {
			var ok bool
			if at, ok = skipEntropyData(data, at); !ok {
				return layout{}, false
			}
		}
	}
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
// where the image ends. It reports false for a PNG that breaks off, or that breaks the format's structure on the
// way.
func walkPNG(data []byte) (layout, bool) {
	if !bytes.HasPrefix(data, []byte(pngSignature)) {
		return layout{}, false
	}
	at := len(pngSignature)
	for first := true; ; first = false {
		// A chunk is its data's length, its type, its data and a CRC of its type and data.
		if at+12 > len(data) {
			return layout{}, false
		}
		length := binary.BigEndian.Uint32(data[at:])
		if length > 1<<31-1 || uint64(length) > uint64(len(data)-at-12) {
			return layout{}, false
		}
		end := at + 12 + int(length)
		kind := data[at+4 : at+8]
		if crc32.ChecksumIEEE(data[at+4:end-4]) != binary.BigEndian.Uint32(data[end-4:]) || !isChunkType(kind) ||
			first != (string(kind) == "IHDR") {
			return layout{}, false
		}
		if string(kind) == "IEND" {
			return layout{end: end}, true
		}
		at = end
	}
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
