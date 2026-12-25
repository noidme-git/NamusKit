package main

import (
	"context"
	"errors"
	"fmt"
	"iter"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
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

// TestACrowdedSecondIsReadWhole: anyone may date more gift wraps for the report key into one second than the relay
// gives in a read over its socket, so a worker that read the relay's stored wraps there would miss a report past the
// relay's cap, which then stays unanswered until its wrap is gone. Read through the relay's scan, the second is read
// whole: the report past the cap is handed on, and no stored event is read over the socket.
func TestACrowdedSecondIsReadWhole(t *testing.T) {
	clock := testkit.NewManualClock(start)
	reportKey := contracttest.NewMailbox(reportSeed, nil, clock.Now, wrap.Options{}).PublicKey()
	reporter := contracttest.NewMailbox("reporter", nil, clock.Now, wrap.Options{})
	report, err := reporter.Wrap(context.Background(), nostr.Event{CreatedAt: start.Unix(), Kind: 1984,
		Tags: [][]string{}}, reportKey)
	if err != nil {
		t.Fatal(err)
	}
	// A page of wraps and one more, in the report's second, all with IDs below its own, so the relay, which gives a
	// second's events the lowest ID first, gives the report last, past its cap.
	crowd := make([]nostr.Event, follow.DefaultPage+1)
	for index := range crowd {
		crowd[index] = nostr.Event{ID: fmt.Sprintf("%064x", index+1), PubKey: report.PubKey,
			CreatedAt: report.CreatedAt, Kind: 1059, Tags: [][]string{{"p", reportKey}}}
	}
	if report.ID <= crowd[len(crowd)-1].ID {
		t.Fatal("the report's ID sorts among the crowd's")
	}
	socket := cappedRelay{Source: followtest.NewSource(), cap: follow.DefaultPage}
	scan := followtest.NewSource()
	socket.Store(append(crowd, report)...)
	scan.Store(append(crowd, report)...)

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	link := relaylink.Link{Live: socket, Stored: scan}
	follower, err := link.Follower(reportsTo(reportKey), follow.Options{Clock: clock, OnState: func(s follow.State) {
		if s == follow.Live {
			cancel()
		}
	}})
	if err != nil {
		t.Fatalf("follower: %v", err)
	}
	var handed []string
	err = follower.Run(ctx, func(e nostr.Event) error {
		handed = append(handed, e.ID)
		return nil
	})
	if !errors.Is(err, context.Canceled) {
		t.Fatalf("Run = %v, want it stopped once live", err)
	}
	if !slices.Contains(handed, report.ID) {
		t.Errorf("the backfill handed on %d wraps, not the report past the relay's cap", len(handed))
	}
	if len(handed) != len(crowd)+1 {
		t.Errorf("the backfill handed on %d wraps, want all %d of the second", len(handed), len(crowd)+1)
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
