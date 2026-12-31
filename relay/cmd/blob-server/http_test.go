package main

import (
	"bytes"
	"io"
	"net/http"
	"testing"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// TestTheBodysBoundIsTheMostARouteReads: the server reads no request's body past the most any of its routes reads
// (package httpserver): the largest blob any namespace takes, or a report and the byte that shows it's too long,
// whichever is more. So a route that reads its body whole holds no more of the server than that, and no route's own
// answer to a body too long changes.
func TestTheBodysBoundIsTheMostARouteReads(t *testing.T) {
	photos := spec{name: "photos", hosts: []string{host}, profile: publicImages()}
	sealed := spec{name: "sealed", hosts: []string{"sealed.example.com"}, profile: sealedTransit()}
	for _, test := range []struct {
		name  string
		specs []spec
		want  int64
	}{
		{"the largest blob a namespace takes", []spec{photos, sealed}, 1 << 20},
		{"a report and a byte, past every blob", []spec{sealed}, bloblife.MaxReportBytes + 1},
	} {
		t.Run(test.name, func(t *testing.T) {
			f := newFixtureOf(t, test.specs...)
			var list []blob.Namespace[*site]
			for _, sp := range f.spaces {
				list = append(list, blob.Namespace[*site]{Name: sp.name, Hosts: sp.hosts, Store: sp.root,
					Profile: sp.site})
			}
			if got := largestBody(list); got != test.want {
				t.Errorf("the most a route reads is %d bytes, want %d", got, test.want)
			}
		})
	}
}

// countingReader counts the bytes read from it.
type countingReader struct {
	reader io.Reader
	read   int
}

func (c *countingReader) Read(p []byte) (int, error) {
	n, err := c.reader.Read(p)
	c.read += n
	return n, err
}

// TestReportReadsABoundedBody: a report's body is read up to bloblife.MaxReportBytes and a byte more, however much a
// client sends.
func TestReportReadsABoundedBody(t *testing.T) {
	f := newFixture(t, publicImages())
	body := &countingReader{reader: bytes.NewReader(make([]byte, 1<<20))}
	r := request(http.MethodPut, "/report", nil)
	r.Body, r.ContentLength = io.NopCloser(body), 1<<20
	wantRefusal(t, f.do(r), http.StatusBadRequest, nostr.CodeInvalid, "blob.report")
	if body.read > bloblife.MaxReportBytes+1 {
		t.Errorf("read %d bytes of the body, want at most %d", body.read, bloblife.MaxReportBytes+1)
	}
}
