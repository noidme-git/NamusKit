package blobstore_test

import (
	"context"
	"errors"
	"fmt"
	"io/fs"
	"iter"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/blobstore"
	"github.com/noidme-git/NamusKit/relay/blobstore/blobstoretest"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// origin is the namespace's origin in the tests, made up for them.
const origin = "https://blobs.example"

// The retention clocks of the tests' namespace: public images' defaults.
const (
	orphanAfter = 48 * time.Hour
	unusedAfter = 30 * 24 * time.Hour
	every       = time.Hour
)

// watchedClock is a manual clock that tells the test each wait it's asked for, once the wait is set, so the test
// moves the clock only once the code waits on it.
type watchedClock struct {
	*testkit.ManualClock
	waits chan time.Duration
}

func newWatchedClock() watchedClock {
	return watchedClock{ManualClock: testkit.NewManualClock(start), waits: make(chan time.Duration, 64)}
}

func (c watchedClock) After(d time.Duration) <-chan time.Time {
	fire := c.ManualClock.After(d)
	c.waits <- d
	return fire
}

// waitFor waits until the code has asked the clock for count waits more.
func (c watchedClock) waitFor(t *testing.T, count int) {
	t.Helper()
	for range count {
		select {
		case <-c.waits:
		case <-time.After(10 * time.Second):
			t.Fatal("the code never waited on the clock")
		}
	}
}

// namespace is a blob server's state in a test: its store, index, rules, relay and cache.
type namespace struct {
	clock   watchedClock
	store   *blobstoretest.Store
	index   *blobstore.Index
	life    *bloblife.Lifecycle
	relay   *followtest.Source
	purger  *contracttest.CachePurger
	sweeper *blobstore.Sweeper
}

// newNamespace makes a namespace of public images, read from a relay of kind 1 events, with its sweeper's options as
// each of changes changes them.
func newNamespace(t *testing.T, changes ...func(*blobstore.SweeperOptions)) *namespace {
	t.Helper()
	n := &namespace{clock: newWatchedClock(), store: &blobstoretest.Store{}, relay: followtest.NewSource(),
		purger: &contracttest.CachePurger{}}
	n.index = openIndex(t, n.store, indexOptions(t.TempDir()))
	life, err := bloblife.New(bloblife.Options{
		Policy: bloblife.Policy{ServePending: true, OrphanAfter: orphanAfter, UnusedAfter: unusedAfter},
		Bans:   func() *bans.List { return bans.Parse(nil) },
		Now:    n.clock.Now,
	})
	if err != nil {
		t.Fatal(err)
	}
	n.life = life
	options := blobstore.SweeperOptions{
		Index:     n.index,
		Lifecycle: n.life,
		Purger:    n.purger,
		Origins:   []string{origin},
		Source:    n.relay,
		Filter:    nostr.Filter{Kinds: []nostr.Kind{1}},
		Every:     every,
		Clock:     n.clock,
	}
	for _, change := range changes {
		change(&options)
	}
	n.sweeper, err = blobstore.NewSweeper(options)
	if err != nil {
		t.Fatal(err)
	}
	return n
}

// upload has alice upload data as a JPEG, now on the namespace's clock, and returns its hash.
func (n *namespace) upload(t *testing.T, data string) string {
	t.Helper()
	hash := hashOf([]byte(data))
	blob := contract.BlobRef{Hash: hash, Type: "image/jpeg", Size: int64(len(data))}
	upload, err := n.store.Create()
	if err != nil {
		t.Fatal(err)
	}
	defer upload.Discard()
	if _, err := upload.Write([]byte(data)); err != nil {
		t.Fatal(err)
	}
	_, _, err = n.index.Update(hash, func(known bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		record, err := n.life.Upload(alice, blob, known)
		if err != nil {
			return known, bloblife.Effects{}, err
		}
		return record, bloblife.Effects{}, upload.Commit(hash)
	})
	if err != nil {
		t.Fatal(err)
	}
	return hash
}

// hold has a moderator's ticket hold the blob hash names.
func (n *namespace) hold(t *testing.T, hash, ticket string) {
	t.Helper()
	_, _, err := n.index.Update(hash, func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		held, err := n.life.Hold(record, ticket)
		return held, bloblife.Effects{}, err
	})
	if err != nil {
		t.Fatal(err)
	}
}

// held reports whether the namespace holds the blob hash names: its bytes and its record.
func (n *namespace) held(t *testing.T, hash string) bool {
	t.Helper()
	blob, err := n.store.Open(hash)
	if err == nil {
		_ = blob.Close()
	}
	record := n.index.Record(hash)
	if (err == nil) != (record.Blob.Hash != "") {
		t.Fatalf("the store and the index disagree about %s…: Open: %v, record %+v", hash[:4], err, record)
	}
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		t.Fatal(err)
	}
	return err == nil
}

// sweep runs one sweep and fails the test on its error.
func (n *namespace) sweep(t *testing.T) {
	t.Helper()
	if err := n.sweeper.Sweep(context.Background()); err != nil {
		t.Fatal(err)
	}
}

// note is a kind 1 event made an hour before the tests start, numbered n, with tags and content.
func note(number int, content string, tags ...[]string) nostr.Event {
	return nostr.Event{ID: fmt.Sprintf("%064x", number), PubKey: bob, CreatedAt: start.Add(-time.Hour).Unix(), Kind: 1,
		Tags: tags, Content: content}
}

// urls are the URLs a cache keeps of a JPEG the namespace serves, as a purge drops them.
func urls(hash string) []string {
	return []string{origin + "/" + hash, origin + "/" + hash + ".jpg"}
}

// TestTheSweeperRemovesAnOrphanAndKeepsAHeldOne: once the orphan clock has run, a sweep deletes a blob no stored
// event names, and purges its URLs, and keeps one a ticket holds and one an event names, which it marks named now.
func TestTheSweeperRemovesAnOrphanAndKeepsAHeldOne(t *testing.T) {
	n := newNamespace(t)
	orphan, held, named := n.upload(t, "an orphan"), n.upload(t, "a held photo"), n.upload(t, "a listing's photo")
	n.hold(t, held, "T-2026-0042")
	n.relay.Store(note(1, "", []string{"image", origin + "/" + named + ".jpg"}))

	n.clock.Advance(orphanAfter - time.Minute)
	n.sweep(t)
	for _, hash := range []string{orphan, held, named} {
		if !n.held(t, hash) {
			t.Fatalf("a sweep before the orphan clock ran deleted %s…", hash[:4])
		}
	}

	n.clock.Advance(time.Minute)
	n.sweep(t)
	if n.held(t, orphan) {
		t.Fatal("the sweep kept the orphan")
	}
	if !n.held(t, held) || !n.held(t, named) {
		t.Fatal("the sweep deleted a held or a named blob")
	}
	if got := n.index.Record(named).Referenced; !got.Equal(n.clock.Now()) {
		t.Fatalf("the named blob was last named at %v, want the sweep's time %v", got, n.clock.Now())
	}
	if got := n.purger.Purged(); !reflect.DeepEqual(got, [][]string{urls(orphan)}) {
		t.Fatalf("the sweep purged %v, want the orphan's URLs", got)
	}
	if owed := n.index.Purges(); len(owed) != 0 {
		t.Fatalf("the index still owes purges of %v", owed)
	}
}

// TestABlobNamedOnlyWhileItsEventIsStored: a blob the relay's stored events stop naming, as when its listing is
// deleted, is deleted once the unused clock has run since a sweep last found it named; and an event names a blob only
// by its URL at the namespace's origin, its hash in lowercase, in a tag or in the text, ending there, at an extension,
// a query or a fragment.
func TestABlobNamedOnlyWhileItsEventIsStored(t *testing.T) {
	n := newNamespace(t)
	inTag, inMeta, inText := n.upload(t, "in an image tag"), n.upload(t, "in an imeta tag"), n.upload(t, "in the text")
	elsewhere, capitals, longer := n.upload(t, "on another host"), n.upload(t, "in capitals"), n.upload(t, "longer")
	withQuery, withFragment := n.upload(t, "with a query"), n.upload(t, "with a fragment")
	listing := note(1, "", []string{"image", origin + "/" + inTag})
	n.relay.Store(
		listing,
		note(2, "", []string{"imeta", "url " + origin + "/" + inMeta + ".jpg", "m image/jpeg"}),
		note(3, "a photo: "+origin+"/"+inText+".jpg, see it"),
		note(4, "", []string{"image", "https://other.example/" + elsewhere}),
		note(5, "", []string{"image", origin + "/" + strings.ToUpper(capitals)}),
		note(6, "", []string{"image", origin + "/" + longer + "0"}),
		note(7, "", []string{"image", origin + "/" + withQuery + "?w=640"}),
		note(8, "the photo at "+origin+"/"+withFragment+"#top"),
	)

	n.clock.Advance(orphanAfter)
	n.sweep(t)
	for hash, want := range map[string]bool{inTag: true, inMeta: true, inText: true, elsewhere: false,
		capitals: false, longer: false, withQuery: true, withFragment: true} {
		if got := n.held(t, hash); got != want {
			t.Errorf("after the orphan clock, %s… is held: %v, want %v", hash[:4], got, want)
		}
	}

	n.relay.Remove(listing.ID)
	n.clock.Advance(unusedAfter - time.Minute)
	n.sweep(t)
	n.clock.Advance(time.Minute)
	n.sweep(t)
	if n.held(t, inTag) {
		t.Fatal("the blob whose event the relay no longer stores outlived the unused clock")
	}
	if !n.held(t, inMeta) || !n.held(t, inText) {
		t.Fatal("a blob still named was deleted")
	}
}

// cappedRelay is a relay read over its socket, which gives at most cap events in a stored read, whatever limit the
// read asks for, as a relay caps the limit a read may ask.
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

// TestACrowdedSecondHidesNoBlobFromTheScan: an author may date more events into one second than a relay gives in a
// read, so a read over the relay's socket gives that second's events only up to the relay's cap, and a blob that only
// an event past the cap names would be deleted while in use. Read through the relay's scan, given as Stored, beside
// the socket or alone, a sweep reads the second whole, finds every blob its events name and deletes none of them, and
// reads no stored event over the socket.
func TestACrowdedSecondHidesNoBlobFromTheScan(t *testing.T) {
	tests := []struct {
		name   string
		socket bool // whether the sweeper has the relay's socket as its Source too
	}{
		{"the scan as Stored, beside the relay's socket", true},
		{"the scan alone, as Stored", false},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			socket := cappedRelay{Source: followtest.NewSource(), cap: follow.DefaultPage}
			n := newNamespace(t, func(o *blobstore.SweeperOptions) {
				o.Source, o.Stored = nil, o.Source
				if tc.socket {
					o.Source = socket
				}
			})
			first, past := n.upload(t, "named first in the second"), n.upload(t, "named past the relay's cap")
			crowd := make([]nostr.Event, follow.DefaultPage+2)
			for index := range crowd {
				crowd[index] = note(index+1, "")
			}
			crowd[0].Tags = [][]string{{"image", origin + "/" + first + ".jpg"}}
			crowd[len(crowd)-1].Tags = [][]string{{"image", origin + "/" + past + ".jpg"}}
			n.relay.Store(crowd...)
			socket.Store(crowd...)

			n.clock.Advance(orphanAfter)
			n.sweep(t)
			if keptFirst, keptPast := n.held(t, first), n.held(t, past); !keptFirst || !keptPast {
				t.Fatalf("after the orphan clock, the blob named first is held: %v, and the one named past the "+
					"relay's cap: %v; want both", keptFirst, keptPast)
			}
			if reads := socket.Requests(); len(reads) != 0 {
				t.Fatalf("the sweep read the socket %d times; want none, as it reads stored events from the scan",
					len(reads))
			}
		})
	}
}

// TestASweepThatCantReadTheRelayDeletesNothing: a relay that can't be read for a whole sweep's time ends the read,
// and the sweep deletes nothing by the clocks that need it, since it can't tell which blobs are named.
func TestASweepThatCantReadTheRelayDeletesNothing(t *testing.T) {
	n := newNamespace(t)
	hash := n.upload(t, "a photo whose event the sweep can't read")
	n.clock.Advance(orphanAfter)
	n.relay.Fail(errors.New("connection refused"), errors.New("connection refused"))

	done := make(chan error, 1)
	go func() { done <- n.sweeper.Sweep(context.Background()) }()
	n.clock.waitFor(t, 2) // the sweep's time, and the read's wait to try again
	n.clock.Advance(every)
	if err := <-done; err == nil {
		t.Fatal("a sweep that never read the relay: nil error")
	}
	if !n.held(t, hash) {
		t.Fatal("a sweep that never read the relay deleted a blob")
	}
}

// TestAPurgeThatFailsIsTriedAgain: a purge the cache refuses stays owed, and the next sweep, or the server's own call
// once it has deleted a blob, tries it again until it succeeds.
func TestAPurgeThatFailsIsTriedAgain(t *testing.T) {
	n := newNamespace(t)
	orphan, takenDown := n.upload(t, "an orphan"), n.upload(t, "a photo a moderator takes down")
	failing := true
	n.purger.Answer = func([]string) error {
		if failing {
			return errors.New("the cache's service is down")
		}
		return nil
	}
	n.clock.Advance(orphanAfter - time.Minute)
	n.sweep(t)
	if _, _, err := n.index.Update(takenDown, func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
		return record, n.life.Takedown(record), nil
	}); err != nil {
		t.Fatal(err)
	}
	if err := n.sweeper.Purge(context.Background()); err == nil {
		t.Fatal("a purge the cache refused: nil error")
	}
	n.clock.Advance(time.Minute)
	if err := n.sweeper.Sweep(context.Background()); err == nil {
		t.Fatal("a sweep whose purges the cache refused: nil error")
	}
	if owed := n.index.Purges(); len(owed) != 2 {
		t.Fatalf("the index owes %v, want both blobs' purges", owed)
	}

	failing = false
	n.sweep(t)
	if owed := n.index.Purges(); len(owed) != 0 {
		t.Fatalf("the index owes %v after the cache came back", owed)
	}
	purged := n.purger.Purged()
	for _, hash := range []string{orphan, takenDown} {
		if !slices.ContainsFunc(purged, func(got []string) bool { return slices.Equal(got, urls(hash)) }) {
			t.Errorf("%s…'s URLs were never purged: %v", hash[:4], purged)
		}
	}
}

// TestRunSweepsAtOnceAndThenOnTheClock: Run sweeps as it starts and then each time its period passes, until its
// context ends.
func TestRunSweepsAtOnceAndThenOnTheClock(t *testing.T) {
	n := newNamespace(t)
	hash := n.upload(t, "an orphan")
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { done <- n.sweeper.Run(ctx) }()
	n.clock.waitFor(t, 2) // the first sweep's read, then the wait for the next sweep
	if !n.held(t, hash) {
		t.Fatal("the first sweep deleted a blob uploaded now")
	}
	n.clock.Advance(orphanAfter)
	n.clock.waitFor(t, 2)
	if n.held(t, hash) {
		t.Fatal("the sweep after the orphan clock kept the orphan")
	}
	cancel()
	if err := <-done; !errors.Is(err, context.Canceled) {
		t.Fatalf("Run: %v, want context.Canceled", err)
	}
}

// TestNewSweeperRefusesOptionsItCantSweepWith: an index, a lifecycle, and, to read a relay or purge a cache, an
// origin to find URLs at, are required; an origin is a URL's scheme and host alone; and the filter is one a follower
// reads with no since or until, as only a read of every stored event tells which blobs no event names.
func TestNewSweeperRefusesOptionsItCantSweepWith(t *testing.T) {
	n := newNamespace(t)
	valid := blobstore.SweeperOptions{Index: n.index, Lifecycle: n.life, Origins: []string{origin},
		Source: n.relay, Filter: nostr.Filter{Kinds: []nostr.Kind{1}}}
	limit, since, until := int64(10), start.Add(-24*time.Hour).Unix(), start.Unix()
	tests := []struct {
		name   string
		change func(*blobstore.SweeperOptions)
		want   error
	}{
		{"no index", func(o *blobstore.SweeperOptions) { o.Index = nil }, blobstore.ErrOptions},
		{"no lifecycle", func(o *blobstore.SweeperOptions) { o.Lifecycle = nil }, blobstore.ErrOptions},
		{"a relay and no origin", func(o *blobstore.SweeperOptions) { o.Origins = nil }, blobstore.ErrOptions},
		{"an origin with no scheme", func(o *blobstore.SweeperOptions) { o.Origins = []string{"blobs.example"} },
			blobstore.ErrOptions},
		{"an origin with a path", func(o *blobstore.SweeperOptions) {
			o.Origins = []string{origin + "/photos"}
		}, blobstore.ErrOptions},
		{"an origin with a query", func(o *blobstore.SweeperOptions) { o.Origins = []string{origin + "?a=b"} },
			blobstore.ErrOptions},
		{"a period below zero", func(o *blobstore.SweeperOptions) { o.Every = -time.Second }, blobstore.ErrOptions},
		{"a filter no follower reads", func(o *blobstore.SweeperOptions) { o.Filter.Limit = &limit },
			follow.ErrFilter},
		{"a filter with a since", func(o *blobstore.SweeperOptions) { o.Filter.Since = &since }, blobstore.ErrOptions},
		{"a filter with an until", func(o *blobstore.SweeperOptions) { o.Filter.Until = &until }, blobstore.ErrOptions},
		{"a cache and no origin", func(o *blobstore.SweeperOptions) {
			o.Source, o.Origins, o.Purger = nil, nil, n.purger
		}, blobstore.ErrOptions},
		{"a scan and no origin", func(o *blobstore.SweeperOptions) {
			o.Source, o.Stored, o.Origins = nil, n.relay, nil
		}, blobstore.ErrOptions},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			options := valid
			test.change(&options)
			if _, err := blobstore.NewSweeper(options); !errors.Is(err, test.want) {
				t.Fatalf("NewSweeper: %v, want %v", err, test.want)
			}
		})
	}
	noRelay := valid
	noRelay.Source, noRelay.Origins = nil, nil
	if _, err := blobstore.NewSweeper(noRelay); err != nil {
		t.Fatalf("NewSweeper with no relay to read, as for sealed bytes: %v", err)
	}
}
