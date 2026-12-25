package main

import (
	"context"
	"fmt"
	"iter"
	"net/http"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// cappedRelay is a relay read over its socket, which gives at most cap events in a stored read, whatever limit the read
// asks for, as a relay caps the limit a read may ask.
type cappedRelay struct {
	*followtest.Source
	cap int64
}

// Events reads as the relay does, with a stored read held to the relay's cap.
func (c cappedRelay) Events(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[nostr.Event, error], error) {
	if !live && (f.Limit == nil || *f.Limit > c.cap) {
		f.Limit = &c.cap
	}
	return c.Source.Events(ctx, f, live)
}

// TestACrowdedSecondIsReadWhole: an author may date more events into one second than the relay gives in a read over
// its socket, so a namespace that read the relay's stored events there would miss those past the relay's cap: it would
// refuse a key known only by such an event, and delete a blob only such an event names while it's in use. Read through
// the relay's scan, the second is read whole, by the namespace's known keys and its sweeps alike: the key's upload is
// taken, the blob is kept, and no stored event is read over the socket.
func TestACrowdedSecondIsReadWhole(t *testing.T) {
	const orphanAfter = 48 * time.Hour
	p := publicImages()
	p.Uploaders = uploadersRelayKnown
	p.Retention.OrphanAfter = config.Duration(orphanAfter)
	socket := cappedRelay{Source: followtest.NewSource(), cap: follow.DefaultPage}
	scan := followtest.NewSource()
	f := newFixtureOf(t, spec{name: "photos", hosts: []string{host}, profile: p, relay: socket, stored: scan})
	photos := f.only()
	first := photos.hold(t, photo(t, 61), "image/jpeg", alice.PublicKey(), nil)
	past := photos.hold(t, photo(t, 62), "image/jpeg", alice.PublicKey(), nil)
	// A second of a page of events and two more, the lowest IDs first, as a relay orders a second's events: the first
	// names one blob, and the last, past the relay's cap, is the one event of its author's, and names the other.
	crowd := make([]nostr.Event, follow.DefaultPage+2)
	for index := range crowd {
		crowd[index] = nostr.Event{ID: fmt.Sprintf("%064x", index+1), PubKey: alice.PublicKey(),
			CreatedAt: start.Add(-time.Hour).Unix(), Kind: 1, Tags: [][]string{}}
	}
	crowd[0].Tags = [][]string{{"image", "https://" + host + "/" + first + ".jpg"}}
	last := &crowd[len(crowd)-1]
	last.PubKey, last.Tags = dave.PublicKey(), [][]string{{"image", "https://" + host + "/" + past + ".jpg"}}
	socket.Store(crowd...)
	scan.Store(crowd...)

	f.start()
	select {
	case <-photos.site.authors.ready():
	case <-time.After(10 * time.Second):
		t.Fatal("the namespace never read its relay's stored events")
	}
	if answer := f.upload(dave, photo(t, 63)); answer.StatusCode != http.StatusCreated {
		t.Errorf("the upload of a key known only past the relay's cap answered %d (%q), want 201",
			answer.StatusCode, answer.Header.Get("X-Reason"))
	}
	f.clock.Advance(orphanAfter)
	if err := photos.site.sweeper.Sweep(context.Background()); err != nil {
		t.Fatalf("the sweep failed: %v", err)
	}
	if !photos.holds(first) || !photos.holds(past) {
		t.Errorf("after the orphan clock, the blob named first is held: %t, and the one named past the relay's cap: "+
			"%t; want both", photos.holds(first), photos.holds(past))
	}
	storedReads := 0
	for _, read := range socket.Requests() {
		if !read.Live {
			storedReads++
		}
	}
	if storedReads > 0 {
		t.Errorf("%d reads of stored events over the socket; want none, as the scan gives them", storedReads)
	}
}
