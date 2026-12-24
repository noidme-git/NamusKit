package blob_test

import (
	"bytes"
	"crypto/sha256"
	"errors"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/blob"
)

// TestEveryRefusalHasItsID pins the id each refusal carries in its X-Reason header. A client maps the id to its own
// words, so an id stays the same once a client knows it: the ids are written out here, never taken from the
// constants, and changing one fails this test.
func TestEveryRefusalHasItsID(t *testing.T) {
	photo := jpegOf(t, 64, 48)
	digest := blob.Digest(sha256.Sum256(photo))
	other := blob.Digest(sha256.Sum256([]byte("another blob")))
	spaces, err := blob.NewNamespaces([]blob.Namespace[struct{}]{
		{Name: "photos", Hosts: []string{"photos.example.org"}, Store: "/srv/blobs/photos"},
	})
	if err != nil {
		t.Fatal(err)
	}
	accept := func(rules blob.Rules, data []byte) func() error {
		return func() error {
			_, err := rules.Accept(bytes.NewReader(data))
			return err
		}
	}
	tests := []struct {
		name   string
		refuse func() error
		id     string
	}{
		{"an empty upload", accept(jpegOnly(), nil), "blob.empty"},
		{"an upload larger than maxBytes", accept(with(jpegOnly(), func(r *blob.Rules) { r.MaxBytes = 16 }), photo),
			"blob.size"},
		{"HEIC, where the namespace takes the JPEG an app prepares", accept(jpegOnly(), heic()), "blob.type"},
		{"WebP, where the namespace takes JPEG", accept(jpegOnly(), webp()), "blob.type"},
		{"a truncated JPEG", accept(jpegOnly(), photo[:len(photo)/2]), "blob.corrupt"},
		{"a JPEG with a page after its end", accept(jpegOnly(), joined(photo, []byte("<html></html>"))),
			"blob.trailing"},
		{"a JPEG wider than maxSide", accept(jpegOnly(), jpegClaiming(t, 4096, 8)), "blob.side"},
		{"a pixel bomb", accept(bombRules(), jpegClaiming(t, 60000, 60000)), "blob.pixels"},
		{"a JPEG of 101 scans", accept(jpegOnly(), withScans(photo, 100)), "blob.scans"},
		{"a location in Exif", accept(jpegOnly(), withSegments(photo, segment(app1, exifWithLocation()))),
			"blob.metadata"},
		{"an auth event for another blob", func() error {
			return blob.Claims{Auth: []string{other.String()}}.Check(digest)
		}, "blob.hash.auth"},
		{"an X-SHA-256 for another blob", func() error {
			return blob.Claims{Auth: []string{digest.String()}, Header: other.String()}.Check(digest)
		}, "blob.hash.header"},
		{"a host no namespace answers on", func() error {
			_, err := spaces.Pick("files.example.org")
			return err
		}, "blob.host"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			err := tc.refuse()
			var reason blob.Reason
			if !errors.As(err, &reason) || string(reason) != tc.id {
				t.Fatalf("refused with %v; want the id %s", err, tc.id)
			}
			checkXReason(t, reason, tc.id)
		})
	}
}

// checkXReason checks the X-Reason header a reason gives: printable ASCII, as a header's value must be, that ends in
// its id in brackets after its own words, with no bracket in the words, so a client finds the id at the end.
func checkXReason(t *testing.T, reason blob.Reason, id string) {
	t.Helper()
	header := reason.Error()
	for _, c := range []byte(header) {
		if c < 0x20 || c > 0x7E {
			t.Fatalf("X-Reason %q has the byte %#x, which a header's value can't hold", header, c)
		}
	}
	words, found := strings.CutSuffix(header, " ["+id+"]")
	if !found || words == "" || strings.ContainsAny(words, "[]") {
		t.Fatalf("X-Reason %q; want its words, then the id in brackets: %q", header, "... ["+id+"]")
	}
	if unknown := blob.Reason("blob.unknown").Words(); words == unknown {
		t.Fatalf("X-Reason %q has the words of a reason the server doesn't know", header)
	}
}
