package blob_test

import (
	"bytes"
	"errors"
	"image"
	"image/color"
	"regexp"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// smallImages take JPEG and PNG up to 64 KiB, 64 pixels a side and 4,096 pixels: bounds a seed's image meets with few
// bytes, so the memory a check may take is small enough to tell a decoded picture from one refused unread.
func smallImages() blob.Rules {
	return blob.Rules{Types: []blob.Type{blob.JPEG, blob.PNG}, MaxBytes: 64 << 10, MaxPixels: 64 * 64, MaxSide: 64}
}

// fuzzRules are the rules the fuzz test reads each blob under: the unit tests' images and sealed bytes, and
// smallImages.
func fuzzRules() []blob.Rules {
	return []blob.Rules{images(), smallImages(), sealedOnly()}
}

// unread are the reasons Accept gives before it decodes a pixel: a size, a type, or what walking the structure and
// reading the header find. Only Corrupt may come after a picture is decoded, from a picture that doesn't decode.
func unread() []blob.Reason {
	return []blob.Reason{blob.Empty, blob.TooLarge, blob.WrongType, blob.WithMetadata, blob.Trailing,
		blob.TooManyScans, blob.SideTooLong, blob.TooManyPixels}
}

// decodeBudget is the most memory Accept may take to decode a picture the rules let through: readBudget, and 8 times
// readFactor bytes for each pixel of the largest picture they take rounded out to a JPEG's 32-pixel blocks, which
// adds at most 64 rows and columns of the longest side and 1,024 pixels. A decoder holds at most 32 bytes for each
// pixel, 64 under the race detector, as readFactor doubles: a progressive JPEG's coefficients, 4 bytes a pixel for
// each of its 4 components, its pixels and their conversion from CMYK, 8; or a PNG at 16 bits a channel, 8, and its
// interlaced passes, 8 more.
func decodeBudget(rules blob.Rules) uint64 {
	pixels := uint64(rules.MaxPixels) + 64*uint64(rules.MaxSide) + 1024
	return readBudget(rules) + 8*readFactor*pixels
}

// countingReader reads data and counts the bytes read.
type countingReader struct {
	data *bytes.Reader
	read int64
}

// Read reads the next bytes and counts them.
func (c *countingReader) Read(p []byte) (int, error) {
	n, err := c.data.Read(p)
	c.read += int64(n)
	return n, err
}

// FuzzAccept reads any bytes as a blob under each of fuzzRules, and holds Accept to its doc, apart from the code: it
// reads at most maxBytes and one byte more; it gives a type the rules take, or one of the package's reasons with no
// type; a refusal unread allocates no more than readBudget, and anything else no more than decodeBudget, so no size
// an image's header claims costs more memory than the rules allow; an image it takes is one image.DecodeConfig reads
// as that type, within maxSide and maxPixels; and a taken image with metadata put in it (Exif in an APP1 segment, or
// a tEXt chunk), or a byte put after its end, is refused, with WithMetadata or Trailing, or as too large. Its seeds
// hold every blob a unit test reads, but the 64 MiB of zeros TestAcceptReadsAtMostMaxBytesAndOne streams, of which
// Accept reads maxBytes and one byte.
func FuzzAccept(f *testing.F) {
	// Beside the unit tables' blobs: a bomb of 65,536 grey pixels in a few hundred bytes, grey, 16-bit and paletted
	// pictures, a JPEG whose ICC segment is its identifier alone, and a JPEG with fill bytes before a marker.
	grey := image.NewGray(image.Rect(0, 0, 16, 16))
	deep := image.NewRGBA64(image.Rect(0, 0, 8, 8))
	deep.Set(3, 3, color.RGBA64{R: 0xffff, A: 0x8000})
	paletted := image.NewPaletted(image.Rect(0, 0, 8, 8), color.Palette{color.Transparent, color.White})
	paletted.SetColorIndex(1, 1, 1)
	photo := jpegOf(f, 16, 16)
	testkit.CheckSeeds(f, f.Name(),
		pngBomb(f, 256),
		encodeJPEG(f, grey), encodePNG(f, grey), encodePNG(f, deep), encodePNG(f, paletted),
		withSegments(photo, segment(app2, []byte("ICC_PROFILE\x00"))),
		joined(photo[:2], []byte{0xFF, 0xFF, 0xFF}, photo[2:]),
	)
	f.Fuzz(func(t *testing.T, data []byte) {
		for _, rules := range fuzzRules() {
			typ, err := checkAcceptLimits(t, rules, data)
			if err == nil && typ != blob.Sealed {
				checkTakenImage(t, rules, data, typ)
			}
		}
	})
}

// checkAcceptLimits reads data under rules and checks what Accept reads, gives and allocates; it gives Accept's
// result.
func checkAcceptLimits(t *testing.T, rules blob.Rules, data []byte) (blob.Type, error) {
	t.Helper()
	upload := &countingReader{data: bytes.NewReader(data)}
	var typ blob.Type
	var err error
	cost := testkit.Measure(func() { typ, err = rules.Accept(upload) })
	if upload.read > int64(rules.MaxBytes)+1 {
		t.Errorf("read %d bytes under a maxBytes of %d", upload.read, rules.MaxBytes)
	}
	reason, isReason := errors.AsType[blob.Reason](err)
	switch {
	case err == nil && !slices.Contains(rules.Types, typ):
		t.Errorf("took a %q under rules for %v", typ, rules.Types)
	case err != nil && (!isReason || !slices.Contains(append(unread(), blob.Corrupt), reason) || typ != ""):
		t.Errorf("refused with %v (%T) and the type %q", err, err, typ)
	}
	limit := decodeBudget(rules)
	if err != nil && slices.Contains(unread(), reason) || typ == blob.Sealed {
		limit = readBudget(rules)
	}
	if cost.Bytes > limit {
		t.Errorf("Accept of %d bytes under %v, which gave %q, %v, allocated %d bytes; at most %d", len(data),
			rules.Types, typ, err, cost.Bytes, limit)
	}
	return typ, err
}

// checkTakenImage checks an image Accept took as typ under rules against image.DecodeConfig, and that the image with
// metadata put in it, or a byte put after its end, is refused.
func checkTakenImage(t *testing.T, rules blob.Rules, data []byte, typ blob.Type) {
	t.Helper()
	size, format, err := image.DecodeConfig(bytes.NewReader(data))
	formats := map[blob.Type]string{blob.JPEG: "jpeg", blob.PNG: "png"}
	if err != nil || format != formats[typ] || max(size.Width, size.Height) > int(rules.MaxSide) ||
		int64(size.Width)*int64(size.Height) > rules.MaxPixels {
		t.Errorf("took a %s that image.DecodeConfig reads as %s, %dx%d, %v", typ, format, size.Width, size.Height,
			err)
	}
	located := withSegments(data, segment(app1, exifWithLocation()))
	if typ == blob.PNG {
		located = withChunks(data, chunk("tEXt", []byte("Comment\x00taken at home")))
	}
	for _, changed := range []struct {
		name string
		data []byte
		want blob.Reason
	}{
		{"with metadata put in", located, blob.WithMetadata},
		{"with a byte after its end", joined(data, []byte{0}), blob.Trailing},
	} {
		want := changed.want
		if len(changed.data) > int(rules.MaxBytes) {
			want = blob.TooLarge
		}
		if got, err := rules.Accept(bytes.NewReader(changed.data)); !errors.Is(err, want) {
			t.Errorf("a taken %s %s: %q, %v; want %v", typ, changed.name, got, err, want)
		}
	}
}

// FuzzParseDigest reads any text as a digest, as the server reads the X-SHA-256 header and a blob's address, and
// holds ParseDigest to its doc, apart from the code: it takes exactly 64 lowercase hexadecimal digits, as a regular
// expression written from the doc matches them, and refuses anything else with BadDigest alone; and a digest it
// takes writes back as the same text. Its seeds hold every text the unit table reads.
func FuzzParseDigest(f *testing.F) {
	testkit.CheckSeeds(f, f.Name())
	digits := regexp.MustCompile(`^[0-9a-f]{64}$`)
	f.Fuzz(func(t *testing.T, input []byte) {
		text := string(input)
		digest, err := blob.ParseDigest(text)
		switch {
		case digits.MatchString(text):
			if err != nil || digest.String() != text {
				t.Errorf("ParseDigest(%q) = %s, %v", text, digest, err)
			}
		case err != blob.BadDigest || digest != (blob.Digest{}):
			t.Errorf("ParseDigest(%q) = %s, %v; want BadDigest", text, digest, err)
		}
	})
}
