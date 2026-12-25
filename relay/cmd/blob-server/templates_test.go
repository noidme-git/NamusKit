package main

import (
	"bytes"
	"image"
	"image/png"
	"io"
	"net/http"
	"net/netip"
	"reflect"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
)

// The profiles the kit gives to start a namespace from, beside the server that reads them.
const (
	publicImagesTemplate  = "../../templates/blob/public-images.json"
	sealedTransitTemplate = "../../templates/blob/sealed-transit.json"
)

// TestThePublicImagesTemplate: the template for the photos anyone may see reads as this profile, and the server runs
// it. It takes JPEG alone, up to 2 MiB and 4096 pixels a side, with metadata refused, from the keys its relay knows,
// those with an accepted event there; it serves none before a classifier finds it clean, with a ticket's default
// class for a flag; it takes reports; and it deletes a photo no event named within two days of its upload, or none has
// for 30 days. Its 4 megapixels hold every photo the kit prepares at its default, 2048 pixels a side, and bound the
// memory each check takes, about 100 MB at the worst, of which the server runs ruleChecksAtOnce at once whoever
// uploads; so its allowances bound only what each key and each network sends, two uploads at once each.
func TestThePublicImagesTemplate(t *testing.T) {
	got, err := readProfile(publicImagesTemplate)
	if err != nil {
		t.Fatalf("refused: %v", err)
	}
	want := profile{
		V: 1,
		Rules: blob.Rules{Types: []blob.Type{blob.JPEG}, MaxBytes: 2 << 20, MaxPixels: 2048 * 2048, MaxSide: 4096,
			Metadata: blob.RefuseMetadata},
		Safety: safetyProfile{DefaultClass: "review"},
		Retention: retentionProfile{OrphanAfter: config.Duration(48 * time.Hour),
			UnusedAfter: config.Duration(30 * 24 * time.Hour)},
		Reports:   true,
		Uploaders: uploadersRelayKnown,
		Auth:      authProfile{MaxLife: config.Duration(10 * time.Minute), ClockAhead: config.Duration(time.Minute)},
		Quota: quotaProfile{Allowances: []allowanceProfile{
			{Scope: ratelimit.ScopePublicKey, BytesPerDay: 128 << 20, BlobsPerDay: 100, AtOnce: 2},
			{Scope: ratelimit.ScopeNetwork64, BytesPerDay: 512 << 20, BlobsPerDay: 1000, AtOnce: 2},
			{Scope: ratelimit.ScopeNetwork48, BytesPerDay: 2 << 30, BlobsPerDay: 4000},
		}, MaxStoredBytes: 16 << 30},
		Sweep: sweepProfile{Every: config.Duration(time.Hour)},
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("the template reads as\n%+v\nwant\n%+v", got, want)
	}

	f := newFixture(t, got)
	f.only().known.Know(alice.PublicKey(), time.Time{})
	taken := photo(t, 41)
	if answer := f.upload(alice, taken); answer.StatusCode != http.StatusCreated {
		t.Fatalf("a known key's photo answered %d (%q), want 201", answer.StatusCode, answer.Header.Get("X-Reason"))
	}
	served := f.do(request(http.MethodGet, "/"+hashOf(taken)+".jpg", nil))
	if served.StatusCode != http.StatusNotFound {
		t.Errorf("a photo no classifier has found clean is served with %d, want 404", served.StatusCode)
	}
	wantRefusal(t, f.upload(bob, photo(t, 42)), http.StatusForbidden, nostr.CodeRestricted, "")
	var drawn bytes.Buffer
	if err := png.Encode(&drawn, image.NewGray(image.Rect(0, 0, 8, 8))); err != nil {
		t.Fatal(err)
	}
	wantRefusal(t, f.upload(alice, drawn.Bytes()), http.StatusUnsupportedMediaType, nostr.CodeInvalid, "blob.type")
}

// stalledBody is a request's body that gives its first bytes, and then nothing until release closes, when it ends
// early, as a client on a slow network that never sends the rest. It closes started once its first bytes are read.
type stalledBody struct {
	head    []byte
	started chan struct{}
	release <-chan struct{}
	sent    bool
}

func (b *stalledBody) Read(p []byte) (int, error) {
	if !b.sent {
		b.sent = true
		close(b.started)
		return copy(p, b.head), nil
	}
	<-b.release
	return 0, io.ErrUnexpectedEOF
}

// TestThePublicImagesTemplateTakesAnUploadWhileOthersStall: under the template for the photos anyone may see, an
// upload that stalls mid-body holds only what its own key and network may have going at once: with four stalled, from
// two keys on two home networks, as many as their allowances let them send at once, a fifth from another key and
// network still completes.
func TestThePublicImagesTemplateTakesAnUploadWhileOthersStall(t *testing.T) {
	p, err := readProfile(publicImagesTemplate)
	if err != nil {
		t.Fatalf("refused: %v", err)
	}
	f := newFixture(t, p)
	for _, signer := range []nostrtest.Signer{alice, bob, carol} {
		f.only().known.Know(signer.PublicKey(), time.Time{})
	}
	release := make(chan struct{})
	var stalled sync.WaitGroup
	t.Cleanup(func() {
		close(release)
		stalled.Wait()
	})
	from := func(r *http.Request, address string) *http.Request {
		r.RemoteAddr = netip.AddrPortFrom(netip.MustParseAddr(address), 41000).String()
		return r
	}
	for n, sender := range []struct {
		signer  nostrtest.Signer
		address string
	}{{alice, "2001:db8:1:1::5"}, {alice, "2001:db8:1:1::6"}, {bob, "2001:db8:1:2::5"}, {bob, "2001:db8:1:2::6"}} {
		data := photo(t, byte(70+n))
		body := &stalledBody{head: data[:64], started: make(chan struct{}), release: release}
		r := request(http.MethodPut, "/upload", nil, "X-SHA-256", hashOf(data), "Authorization",
			authorization(t, sender.signer, blobauth.VerbUpload, f.clock.Now(), nil, hashOf(data)))
		r.Body, r.ContentLength = io.NopCloser(body), int64(len(data))
		stalled.Go(func() { f.do(from(r, sender.address)) })
		select {
		case <-body.started:
		case <-time.After(10 * time.Second):
			t.Fatalf("stalled upload %d never began to send its bytes", n)
		}
	}
	data := photo(t, 80)
	r := request(http.MethodPut, "/upload", data, "X-SHA-256", hashOf(data), "Authorization",
		authorization(t, carol, blobauth.VerbUpload, f.clock.Now(), nil, hashOf(data)))
	if answer := f.do(from(r, "2001:db8:1:3::5")); answer.StatusCode != http.StatusCreated {
		t.Fatalf("an upload beside four stalled ones answered %d (%q), want 201", answer.StatusCode,
			answer.Header.Get("X-Reason"))
	}
}

// TestThePublicImagesTemplateKnowsEveryAuthor: under the template for the photos anyone may see, a key its relay knows
// is one with an accepted event there, however long ago, while the bound on the keys known keeps it: a key back after
// 35 days, whose photos go up before the event that names them, still uploads them, and a key with no event doesn't.
func TestThePublicImagesTemplateKnowsEveryAuthor(t *testing.T) {
	p, err := readProfile(publicImagesTemplate)
	if err != nil {
		t.Fatalf("refused: %v", err)
	}
	relay := followtest.NewSource()
	relay.Store(signed(t, alice, 1, -35*24*time.Hour))
	f := newFixtureOf(t, spec{name: "photos", hosts: []string{host}, profile: p, relay: relay})
	f.start()
	select {
	case <-f.only().site.authors.ready():
	case <-time.After(10 * time.Second):
		t.Fatal("the namespace never read its relay's stored events")
	}
	if answer := f.upload(alice, photo(t, 43)); answer.StatusCode != http.StatusCreated {
		t.Fatalf("a key whose latest event is 35 days old answered %d (%q), want 201", answer.StatusCode,
			answer.Header.Get("X-Reason"))
	}
	wantRefusal(t, f.upload(bob, photo(t, 44)), http.StatusForbidden, nostr.CodeRestricted, "")
}

// TestTheSealedTransitTemplate: the template for sealed bytes in transit reads as this profile, and the server runs
// it. It takes application/octet-stream in chunks of up to 4 MiB from any key, unread: no decode, no metadata rule,
// no safety check, so it serves each blob at once; it deletes each two days after its upload; and each network has
// a daily allowance and uploads at once, a home's /64 and a site's /48, since the keys are made for one file each.
// An authorization may last 15 minutes, as clients give a chunk's upload time to its expiry.
func TestTheSealedTransitTemplate(t *testing.T) {
	got, err := readProfile(sealedTransitTemplate)
	if err != nil {
		t.Fatalf("refused: %v", err)
	}
	want := profile{
		V:         1,
		Rules:     blob.Rules{Types: []blob.Type{blob.Sealed}, MaxBytes: 4 << 20, Metadata: blob.IgnoreMetadata},
		Safety:    safetyProfile{ServePending: true},
		Retention: retentionProfile{Lifetime: config.Duration(48 * time.Hour)},
		Uploaders: uploadersAnyone,
		Auth:      authProfile{MaxLife: config.Duration(15 * time.Minute), ClockAhead: config.Duration(time.Minute)},
		Quota: quotaProfile{Allowances: []allowanceProfile{
			{Scope: ratelimit.ScopeNetwork64, BytesPerDay: 1 << 30, BlobsPerDay: 2048, AtOnce: 8},
			{Scope: ratelimit.ScopeNetwork48, BytesPerDay: 4 << 30, BlobsPerDay: 8192, AtOnce: 32},
		}, MaxStoredBytes: 16 << 30},
		Sweep: sweepProfile{Every: config.Duration(time.Hour)},
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("the template reads as\n%+v\nwant\n%+v", got, want)
	}

	f := newFixture(t, got)
	chunk := bytes.Repeat([]byte{0xa5}, 4<<20)
	if answer := f.upload(alice, chunk); answer.StatusCode != http.StatusCreated {
		t.Fatalf("a 4 MiB chunk answered %d (%q), want 201", answer.StatusCode, answer.Header.Get("X-Reason"))
	}
	served := f.do(request(http.MethodGet, "/"+hashOf(chunk), nil))
	if served.StatusCode != http.StatusOK || served.Header.Get("Content-Type") != string(blob.Sealed) {
		t.Errorf("the chunk is served with %d and %q, want 200 and %s at once", served.StatusCode,
			served.Header.Get("Content-Type"), blob.Sealed)
	}
	wantRefusal(t, f.upload(bob, append(chunk, 0)), http.StatusRequestEntityTooLarge, nostr.CodeInvalid, "blob.size")
}
