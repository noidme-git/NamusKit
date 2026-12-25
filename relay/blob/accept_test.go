package blob_test

import (
	"bytes"
	"errors"
	"testing"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// jpegOnly takes JPEG up to a mebibyte, a mebipixel and 2048 pixels a side.
func jpegOnly() blob.Rules {
	return blob.Rules{Types: []blob.Type{blob.JPEG}, MaxBytes: 1 << 20, MaxPixels: 1 << 20, MaxSide: 2048}
}

// images takes JPEG and PNG, with jpegOnly's bounds.
func images() blob.Rules {
	rules := jpegOnly()
	rules.Types = []blob.Type{blob.JPEG, blob.PNG}
	return rules
}

// sealedOnly takes sealed bytes up to 4 KiB, unread.
func sealedOnly() blob.Rules {
	return blob.Rules{Types: []blob.Type{blob.Sealed}, MaxBytes: 4096, Metadata: blob.IgnoreMetadata}
}

// with is rules changed by change.
func with(rules blob.Rules, change func(*blob.Rules)) blob.Rules {
	change(&rules)
	return rules
}

// checkAccept checks what Accept says of a blob: its type when want is "", or else the reason it's refused. The blob
// is one of FuzzAccept's seeds.
func checkAccept(t *testing.T, rules blob.Rules, data []byte, wantType blob.Type, want blob.Reason) {
	t.Helper()
	testkit.CheckSeeds(t, "FuzzAccept", data)
	got, err := rules.Accept(bytes.NewReader(data))
	if want != "" {
		var reason blob.Reason
		if !errors.As(err, &reason) || reason != want {
			t.Fatalf("Accept = %q, %v; want the reason %s", got, err, want)
		}
		if got != "" {
			t.Fatalf("a refused blob has the type %q", got)
		}
		return
	}
	if err != nil || got != wantType {
		t.Fatalf("Accept = %q, %v; want %s", got, err, wantType)
	}
}

func TestAcceptTypesAndSizes(t *testing.T) {
	photo := jpegOf(t, 64, 48)
	drawing := pngOf(t, 64, 48)
	tests := []struct {
		name     string
		rules    blob.Rules
		data     []byte
		wantType blob.Type
		want     blob.Reason
	}{
		{"a JPEG", jpegOnly(), photo, blob.JPEG, ""},
		{"a PNG, where PNG is taken", images(), drawing, blob.PNG, ""},
		{"a PNG named as a JPEG, where only JPEG is taken", jpegOnly(), drawing, "", blob.WrongType},
		{"a PNG named as a JPEG, where both are taken: the bytes say PNG", images(), drawing, blob.PNG, ""},
		{"HEIC", images(), heic(), "", blob.WrongType},
		{"WebP", images(), webp(), "", blob.WrongType},
		{"text", images(), []byte("not an image at all"), "", blob.WrongType},
		{"a truncated JPEG", jpegOnly(), photo[:len(photo)/2], "", blob.Corrupt},
		{"a JPEG without its end marker", jpegOnly(), photo[:len(photo)-2], "", blob.Corrupt},
		{"a JPEG with only its start", jpegOnly(), photo[:3], "", blob.Corrupt},
		{"a truncated PNG", images(), drawing[:len(drawing)/2], "", blob.Corrupt},
		{"a PNG without its end chunk", images(), drawing[:len(drawing)-12], "", blob.Corrupt},
		{"a PNG with a chunk's CRC wrong", images(), withChunks(drawing, []byte("\x00\x00\x00\x01gAMA\x00\x00\x00\x00\x00")),
			"", blob.Corrupt},
		{"a JPEG pixel bomb", with(jpegOnly(), func(r *blob.Rules) { r.MaxSide = 1 << 16 }),
			jpegClaiming(t, 60000, 60000), "", blob.TooManyPixels},
		{"a PNG pixel bomb", with(images(), func(r *blob.Rules) { r.MaxSide = 1 << 24 }),
			pngClaiming(t, 1<<20, 1<<20), "", blob.TooManyPixels},
		{"a JPEG wider than maxSide", jpegOnly(), jpegClaiming(t, 4096, 8), "", blob.SideTooLong},
		{"a PNG taller than maxSide", images(), pngClaiming(t, 8, 4096), "", blob.SideTooLong},
		{"a JPEG with more scans than a picture needs", jpegOnly(), withScans(photo, 100), "", blob.TooManyScans},
		{"a JPEG and an archive after it, a polyglot", jpegOnly(), joined(photo, archive()), "", blob.Trailing},
		{"a JPEG and a page after it, a polyglot", jpegOnly(), joined(photo, page()), "", blob.Trailing},
		{"a PNG and a page after it, a polyglot", images(), joined(drawing, page()), "", blob.Trailing},
		{"a PNG and a page in an IDAT after its picture, a polyglot", images(),
			beforeIEND(drawing, chunk("IDAT", page())), "", blob.Trailing},
		{"a PNG and a page after its picture, in its IDAT", images(),
			withPictureData(drawing, joined(pictureData(t, drawing), page())), "", blob.Trailing},
		{"a PNG whose picture is split over two IDAT chunks", images(),
			withPictureData(drawing, pictureData(t, drawing)[:100], pictureData(t, drawing)[100:]), blob.PNG, ""},
		{"a JPEG and a second JPEG after it", jpegOnly(), joined(photo, photo), "", blob.Trailing},
		{"nothing", jpegOnly(), nil, "", blob.Empty},
		{"a JPEG of exactly maxBytes", with(jpegOnly(), func(r *blob.Rules) { r.MaxBytes = sizeOf(photo) }),
			photo, blob.JPEG, ""},
		{"a JPEG a byte over maxBytes", with(jpegOnly(), func(r *blob.Rules) { r.MaxBytes = sizeOf(photo) - 1 }),
			photo, "", blob.TooLarge},
		{"sealed bytes", sealedOnly(), sealed(t, 4096), blob.Sealed, ""},
		{"sealed bytes a byte over maxBytes", sealedOnly(), sealed(t, 4097), "", blob.TooLarge},
		{"no sealed bytes", sealedOnly(), nil, "", blob.Empty},
		{"a JPEG, where only sealed bytes are taken: taken unread", sealedOnly(), jpegOf(t, 8, 8), blob.Sealed, ""},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			checkAccept(t, tc.rules, tc.data, tc.wantType, tc.want)
		})
	}
}

// sizeOf is a blob's length as a profile gives a size.
func sizeOf(data []byte) config.Size {
	return config.Size(len(data))
}

// failingReader fails on its first read.
type failingReader struct{ err error }

func (r failingReader) Read([]byte) (int, error) { return 0, r.err }

func TestAcceptPassesOnAReadError(t *testing.T) {
	broken := errors.New("the connection dropped")
	for _, rules := range []blob.Rules{jpegOnly(), sealedOnly()} {
		if _, err := rules.Accept(failingReader{broken}); !errors.Is(err, broken) {
			t.Fatalf("Accept = %v; want the reader's error", err)
		}
	}
}

func TestRulesValidate(t *testing.T) {
	tests := []struct {
		name  string
		rules blob.Rules
		want  strict.Errors
	}{
		{"JPEG", jpegOnly(), nil},
		{"JPEG and PNG", images(), nil},
		{"sealed bytes", sealedOnly(), nil},
		{"no types", with(jpegOnly(), func(r *blob.Rules) { r.Types = nil }),
			strict.Errors{{Path: "$.types", Problem: blob.NoTypes}}},
		{"JPEG and sealed bytes", with(jpegOnly(), func(r *blob.Rules) { r.Types = []blob.Type{blob.JPEG, blob.Sealed} }),
			strict.Errors{{Path: "$.types", Problem: blob.ImagesAndSealed}}},
		{"JPEG twice", with(jpegOnly(), func(r *blob.Rules) { r.Types = []blob.Type{blob.JPEG, blob.PNG, blob.JPEG} }),
			strict.Errors{{Path: "$.types[2]", Problem: blob.TypeTwice}}},
		{"sealed bytes twice", with(sealedOnly(), func(r *blob.Rules) { r.Types = []blob.Type{blob.Sealed, blob.Sealed} }),
			strict.Errors{{Path: "$.types[1]", Problem: blob.TypeTwice}}},
		{"a type the server doesn't take", with(jpegOnly(), func(r *blob.Rules) { r.Types = []blob.Type{"image/heic"} }),
			strict.Errors{{Path: "$.types[0]", Problem: blob.BadType}}},
		{"no maxBytes", with(jpegOnly(), func(r *blob.Rules) { r.MaxBytes = 0 }),
			strict.Errors{{Path: "$.maxBytes", Problem: blob.NotAboveZero}}},
		{"images without bounds", with(images(), func(r *blob.Rules) { r.MaxPixels, r.MaxSide = 0, -1 }),
			strict.Errors{{Path: "$.maxPixels", Problem: blob.NotAboveZero}, {Path: "$.maxSide", Problem: blob.NotAboveZero}}},
		{"sealed bytes with image bounds", with(sealedOnly(), func(r *blob.Rules) { r.MaxPixels, r.MaxSide = 1, 1 }),
			strict.Errors{{Path: "$.maxPixels", Problem: blob.ImageBoundForSealed},
				{Path: "$.maxSide", Problem: blob.ImageBoundForSealed}}},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			err := tc.rules.Validate()
			if tc.want == nil {
				if err != nil {
					t.Fatalf("Validate = %v", err)
				}
				return
			}
			var got strict.Errors
			if !errors.As(err, &got) || !equalErrors(got, tc.want) {
				t.Fatalf("Validate = %v; want %v", err, tc.want)
			}
			photo := jpegOf(t, 8, 8)
			testkit.CheckSeeds(t, "FuzzAccept", photo)
			if _, err := tc.rules.Accept(bytes.NewReader(photo)); !errors.As(err, &got) {
				t.Fatalf("Accept with rules that aren't whole = %v; want their refusals", err)
			}
		})
	}
}

// equalErrors reports whether two lists of refusals are the same.
func equalErrors(a, b strict.Errors) bool {
	if len(a) != len(b) {
		return false
	}
	for index := range a {
		if a[index] != b[index] {
			return false
		}
	}
	return true
}

func TestRulesFromAProfile(t *testing.T) {
	tests := []struct {
		name string
		json string
		want strict.Errors
	}{
		{"JPEG and PNG", `{"types":["image/jpeg","image/png"],"maxBytes":2097152,"maxPixels":16777216,"maxSide":4096}`,
			nil},
		{"WebP", `{"types":["image/webp"],"maxBytes":1}`,
			strict.Errors{{Path: "$.types[0]", Problem: blob.BadType}}},
		{"a size as text", `{"types":["image/jpeg"],"maxBytes":"2MB"}`,
			strict.Errors{{Path: "$.maxBytes", Problem: "not a size: a whole number of bytes"}}},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			var rules blob.Rules
			err := strict.Decode([]byte(tc.json), &rules)
			if tc.want == nil {
				if err != nil || rules.Validate() != nil {
					t.Fatalf("Decode = %v, Validate = %v", err, rules.Validate())
				}
				return
			}
			var got strict.Errors
			if !errors.As(err, &got) || !equalErrors(got, tc.want) {
				t.Fatalf("Decode = %v; want %v", err, tc.want)
			}
		})
	}
}
