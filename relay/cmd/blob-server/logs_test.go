package main

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/netip"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// TestTheLogHoldsNoKeyAddressCellOrWordOfASession runs a namespace through a session that reaches each line it logs:
// its relay failing, then read, for the keys it knows; uploads through a trusted proxy and from a client of its own; a
// refusal of each kind the session can meet; a preflight; a blob served, one a check flags, and a list; a report; a
// delete; a sweep; an error of the HTTP server's; and the hour's counts. The requests carry keys, addresses, hashes and
// words, and the relay's events keys, cells and words; the log holds none of them, nor the namespace's host, but
// counts and fixed words.
func TestTheLogHoldsNoKeyAddressCellOrWordOfASession(t *testing.T) {
	never := &testkit.Never{}
	for name, signer := range map[string]nostrtest.Signer{"alice": alice, "bob": bob, "carol": carol, "dave": dave} {
		never.Key(name+"'s key", signer.PublicKey())
	}
	const (
		proxyAddress = "198.51.100.7:52000"
		home         = "2001:db8:5:6::7" // a client behind the proxy, at home
		shop         = "203.0.113.9"     // another, at a shop
		ownClient    = "2001:db8:9:8::1" // a client that reaches the server itself
		testClient   = "192.0.2.1"       // the address a test's request comes from, unless it sets one
	)
	for _, address := range []string{home, shop, ownClient, testClient} {
		never.Address("a client's address", netip.MustParseAddr(address))
	}
	blobs := map[string][]byte{"kestrel": photo(t, 71), "flagged": photo(t, 72), "unknown key's": photo(t, 73),
		"carol's": photo(t, 74), "preflighted": photo(t, 75), "unreadable": []byte("not an image at all")}
	for name, data := range blobs {
		never.Key("the "+name+" blob's hash", hashOf(data))
	}
	kestrel, flagged, carols := hashOf(blobs["kestrel"]), hashOf(blobs["flagged"]), hashOf(blobs["carol's"])

	event := func(name string, signer nostrtest.Signer, offset time.Duration, tags [][]string,
		content string) nostr.Event {
		e, err := signer.Sign(context.Background(), nostr.Event{CreatedAt: start.Add(offset).Unix(), Kind: 1,
			Tags: tags, Content: content})
		if err != nil {
			t.Fatal(err)
		}
		never.Event(name, e.ID, e.Sig, e.PubKey, e.Tags, e.Content)
		return e
	}
	relay := followtest.NewSource()
	relay.Store(
		event("alice's note", alice, -time.Hour, [][]string{{"g", "u4pruydqqvj"}, {"p", bob.PublicKey()},
			{"image", "https://" + host + "/" + kestrel + ".jpg"}}, "kestrel above the harbour"),
		event("carol's note", carol, -2*time.Hour, [][]string{{"g", "gcpvj0e"}}, "accordion tamarind"))
	relay.Fail(errors.New("the relay is starting"))
	p := publicImages()
	p.Uploaders = uploadersRelayKnown
	f := newFixtureOf(t, spec{name: "photos", hosts: []string{host}, profile: p, relay: relay})
	f.serve(proxy{from: []netip.Prefix{netip.MustParsePrefix("198.51.100.0/24")}, header: "X-Client-Address"})
	sp := f.only()
	sp.classifier.Answer = func(blob contract.BlobRef) (contract.SafetyVerdict, error) {
		if blob.Hash == flagged {
			return contract.SafetyVerdict{State: contract.SafetyFlagged, Label: "nudity"}, nil
		}
		return contract.SafetyVerdict{State: contract.SafetyClean}, nil
	}
	f.start()
	f.clock.Advance(f.clock.waitFor(t))
	select {
	case <-sp.site.authors.ready():
	case <-time.After(10 * time.Second):
		t.Fatal("the namespace never read its relay's stored events")
	}

	viaProxy := func(r *http.Request, client string) *http.Request {
		r.RemoteAddr = proxyAddress
		r.Header.Set("X-Client-Address", client)
		return r
	}
	uploadOf := func(signer nostrtest.Signer, data []byte) *http.Request {
		return request(http.MethodPut, "/upload", data, "X-SHA-256", hashOf(data), "Authorization",
			authorization(t, signer, blobauth.VerbUpload, f.clock.Now(), nil, hashOf(data)))
	}
	own := uploadOf(carol, blobs["carol's"])
	own.RemoteAddr = netip.AddrPortFrom(netip.MustParseAddr(ownClient), 41000).String()
	preflighted := hashOf(blobs["preflighted"])
	steps := []struct {
		name   string
		r      *http.Request
		status int
	}{
		{"an upload from home", viaProxy(uploadOf(alice, blobs["kestrel"]), home), http.StatusCreated},
		{"an upload from the shop", viaProxy(uploadOf(alice, blobs["flagged"]), shop), http.StatusCreated},
		{"an upload from the server's own client", own, http.StatusCreated},
		{"an unknown key's upload", viaProxy(uploadOf(dave, blobs["unknown key's"]), home), http.StatusForbidden},
		{"an upload that isn't an image", viaProxy(uploadOf(alice, blobs["unreadable"]), shop),
			http.StatusUnsupportedMediaType},
		{"an upload with no authorization", viaProxy(request(http.MethodPut, "/upload", blobs["preflighted"],
			"X-SHA-256", preflighted), home), http.StatusUnauthorized},
		{"a preflight", viaProxy(request(http.MethodHead, "/upload", nil, "X-SHA-256", preflighted,
			"X-Content-Type", "image/jpeg", "X-Content-Length", "5000", "Authorization",
			authorization(t, alice, blobauth.VerbUpload, f.clock.Now(), nil, preflighted)), home), http.StatusOK},
	}
	for _, step := range steps {
		if answer := f.do(step.r); answer.StatusCode != step.status {
			t.Fatalf("%s answered %d (%q), want %d", step.name, answer.StatusCode, answer.Header.Get("X-Reason"),
				step.status)
		}
	}
	sp.site.safety.wait()
	report, err := bob.Sign(context.Background(), nostr.Event{CreatedAt: start.Unix(), Kind: 1984,
		Tags: [][]string{{"x", kestrel, "spam"}, {"p", alice.PublicKey()}}, Content: "saffron velvet counterfeit"})
	if err != nil {
		t.Fatal(err)
	}
	never.Event("bob's report", report.ID, report.Sig, report.PubKey, report.Tags, report.Content)
	raw, err := json.Marshal(report)
	if err != nil {
		t.Fatal(err)
	}
	steps = []struct {
		name   string
		r      *http.Request
		status int
	}{
		{"a blob served", viaProxy(request(http.MethodGet, "/"+kestrel+".jpg", nil), home), http.StatusOK},
		{"a blob a check flagged", viaProxy(request(http.MethodGet, "/"+flagged+".jpg", nil), shop),
			http.StatusNotFound},
		{"a key's list", viaProxy(request(http.MethodGet, "/list/"+alice.PublicKey(), nil, "Authorization",
			authorization(t, alice, blobauth.VerbList, f.clock.Now(), nil)), home), http.StatusOK},
		{"a report", viaProxy(request(http.MethodPut, "/report", raw), home), http.StatusNoContent},
		{"a delete", request(http.MethodDelete, "/"+carols, nil, "Authorization",
			authorization(t, carol, blobauth.VerbDelete, f.clock.Now(), nil, carols)), http.StatusNoContent},
	}
	for _, step := range steps {
		if answer := f.do(step.r); answer.StatusCode != step.status {
			t.Fatalf("%s answered %d (%q), want %d", step.name, answer.StatusCode, answer.Header.Get("X-Reason"),
				step.status)
		}
	}
	if err := sp.site.sweeper.Sweep(context.Background()); err != nil {
		t.Fatalf("the sweep failed: %v", err)
	}
	f.clock.waitFor(t) // the sweep's read waits on the clock for a sweep's time at most, so the next wait is the counts'
	var httpErrors atomic.Int64
	server := newHTTPServer(f.handler, limitsConfig{}, 1<<20, func() { httpErrors.Add(1) })
	server.ErrorLog.Print("http: TLS handshake error from " + testClient + ":41000: EOF")
	if httpErrors.Load() != 1 {
		t.Errorf("the HTTP server's error counted %d times, want once", httpErrors.Load())
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	go sp.site.counts.Run(ctx)
	f.clock.waitFor(t)
	f.clock.Advance(time.Hour)
	f.clock.waitFor(t)

	lines := f.lines.all()
	log := strings.Join(lines, "\n")
	// The lines the session reaches, so a log that held nothing at all can't pass for a log that holds nothing
	// private.
	for _, want := range []string{
		"known keys: follow: reading again in ",
		"blobstore: swept: ",
		"blob-server.photos seconds=3600 served=1 uploaded=3 ",
	} {
		if !slices.ContainsFunc(lines, func(line string) bool { return strings.HasPrefix(line, want) }) {
			t.Errorf("no line of the log begins %q:\n%s", want, log)
		}
	}
	never.Check(t, log)
	if strings.Contains(log, host) {
		t.Errorf("the log names the namespace's host:\n%s", log)
	}
}
