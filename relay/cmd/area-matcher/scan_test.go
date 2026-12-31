package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"iter"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/relaylink"
)

// fakeScanFlag, as the test binary's first argument, has the binary act as a relay's scan (TestMain): it prints the
// events of the file the rest of the argument names that the filter, its last argument, matches, as a relay's scan
// of its database does.
const fakeScanFlag = "-fake-scan="

// TestMain runs the tests, or acts as a relay's scan when a test runs the binary as one.
func TestMain(m *testing.M) {
	if len(os.Args) > 2 && strings.HasPrefix(os.Args[1], fakeScanFlag) {
		os.Exit(fakeScan(strings.TrimPrefix(os.Args[1], fakeScanFlag), os.Args[len(os.Args)-1]))
	}
	os.Exit(m.Run())
}

// fakeScan prints the events of the file at path, one event's JSON a line, that filter matches: newest first, of one
// second the lowest ID first, as many as its limit keeps and no more, with no cap of its own. It returns its exit
// code, 1 when it can't.
func fakeScan(path, filter string) int {
	f, err := nostr.ParseFilter([]byte(filter))
	if err != nil {
		return 1
	}
	file, err := os.Open(path)
	if err != nil {
		return 1
	}
	defer file.Close()
	relay := followtest.NewSource()
	lines := bufio.NewScanner(file)
	lines.Buffer(nil, 1<<20)
	for lines.Scan() {
		event, err := nostr.ParseEvent(lines.Bytes())
		if err != nil {
			return 1
		}
		relay.Store(event)
	}
	events, err := relay.Events(context.Background(), f, false)
	if err != nil {
		return 1
	}
	out := bufio.NewWriter(os.Stdout)
	for event, err := range events {
		if err != nil {
			return 1
		}
		line, err := event.MarshalJSON()
		if err != nil {
			return 1
		}
		_, _ = out.Write(append(line, '\n'))
	}
	if out.Flush() != nil {
		return 1
	}
	return 0
}

// cappedRelay is a relay whose stored reads give at most most events, whatever their filter's limit, as a relay caps
// each read over its socket at its own limit.
type cappedRelay struct {
	*followtest.Source
	most int64
}

// Events reads the events f matches, as followtest.Source does, a stored read cut to the relay's cap.
func (r cappedRelay) Events(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[nostr.Event, error], error) {
	if !live && (f.Limit == nil || *f.Limit > r.most) {
		capped := r.most
		f.Limit = &capped
	}
	return r.Source.Events(ctx, f, live)
}

// listingsInOneSecond are count listings, all made in one second, each in lamps' cell, and the file a scan reads them
// from, one event's JSON a line.
func listingsInOneSecond(t *testing.T, count int) ([]nostr.Event, string) {
	t.Helper()
	events := make([]nostr.Event, count)
	var lines strings.Builder
	for index := range events {
		events[index] = listingAt(t, bob(), fmt.Sprintf("lamp-%d", index), testStart-60, "tdr1v", "lamps")
		line, err := json.Marshal(events[index])
		if err != nil {
			t.Fatal(err)
		}
		lines.Write(append(line, '\n'))
	}
	path := filepath.Join(t.TempDir(), "events.jsonl")
	if err := os.WriteFile(path, []byte(lines.String()), 0o600); err != nil {
		t.Fatal(err)
	}
	return events, path
}

// backfilledMatches follows the relay, live from live and stored as relay's configuration says, with a follower made
// as the matcher makes it, until its backfill ends and it goes live, and gives the listings it matched, each once,
// with what the follower logged. A follower whose read fails before it goes live is stopped as it waits to read
// again, and fails the test.
func backfilledMatches(t *testing.T, relay relaylink.Config, live follow.Source) (map[string]bool, []string) {
	t.Helper()
	f := newIntakeFixture(t)
	link, err := relay.Open(f.clock)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	var states []follow.State
	var lines []string
	follower, err := newFollower(relaylink.Link{Live: live, Stored: link.Stored}, []nostr.Kind{30402}, nil, f.store,
		follow.Options{Clock: f.clock,
			OnState: func(s follow.State) {
				states = append(states, s)
				if s == follow.Live || s == follow.Reconnecting {
					cancel()
				}
			},
			Log: func(line string) { lines = append(lines, line) }})
	if err != nil {
		t.Fatal(err)
	}
	if err := follower.Run(ctx, f.intake.handle); !errors.Is(err, context.Canceled) {
		t.Fatalf("the follower ended with %v, want it stopped once live", err)
	}
	if want := []follow.State{follow.Backfilling, follow.Live, follow.Stopped}; !slices.Equal(states, want) {
		t.Fatalf("the follower went %v, logging %q, want %v", states, lines, want)
	}
	matched := map[string]bool{}
	for _, m := range f.alerts.matches {
		matched[m.listing.Identifier] = true
	}
	return matched, lines
}

// TestACrowdedSecondIsReadInFull: the matcher reads the relay's stored listings through its scan, as its
// configuration's default, so every listing of a second that holds more than a page is matched, though the relay's
// socket caps each read at a page; a relay read over its socket alone, where the configuration says it has no scan,
// loses the listings past the cap, and the follower says so.
func TestACrowdedSecondIsReadInFull(t *testing.T) {
	binary, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	// A second that holds more listings than a page of the follower's.
	events, path := listingsInOneSecond(t, follow.DefaultPage+1)
	relayFor := func() follow.Source {
		relay := followtest.NewSource()
		relay.Store(events...)
		return cappedRelay{Source: relay, most: follow.DefaultPage}
	}
	// The socket's host is a name, which a ws:// read refuses before it dials: the live reads come from relayFor.
	scanned := relaylink.Config{URL: "ws://relay.example.org/", MaxMessage: 1 << 16,
		Scan: []string{binary, fakeScanFlag + path}}
	matched, _ := backfilledMatches(t, scanned, relayFor())
	if len(matched) != len(events) {
		t.Errorf("through the scan, the matcher matched %d listings of the crowded second, want all %d",
			len(matched), len(events))
	}

	socketOnly := relaylink.Config{URL: "ws://relay.example.org/", MaxMessage: 1 << 16, SocketOnly: true}
	matched, lines := backfilledMatches(t, socketOnly, relayFor())
	if len(matched) != follow.DefaultPage {
		t.Errorf("over the socket alone, the matcher matched %d listings of the crowded second, want the cap's %d",
			len(matched), follow.DefaultPage)
	}
	if !strings.Contains(strings.Join(lines, "\n"), "a second held a whole page") {
		t.Errorf("over the socket alone, the follower logged %q, want it to say a second held a whole page", lines)
	}
}

// TestTheScanReadsNoMoreThanItsLimit checks the fake scan against package follow's ScanSource: it gives a stored
// read's events newest first, within the filter's limit.
func TestTheScanReadsNoMoreThanItsLimit(t *testing.T) {
	binary, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	events, path := listingsInOneSecond(t, 5)
	scan, err := follow.NewScanSource([]string{binary, fakeScanFlag + path}, follow.ScanOptions{MaxLine: 1 << 16})
	if err != nil {
		t.Fatal(err)
	}
	ctx, stop := context.WithTimeout(context.Background(), 30*time.Second)
	defer stop()
	limit := int64(3)
	read, err := scan.Events(ctx, nostr.Filter{Kinds: []nostr.Kind{30402}, Limit: &limit}, false)
	if err != nil {
		t.Fatal(err)
	}
	given := 0
	for _, err := range read {
		if err != nil {
			t.Fatalf("the scan failed: %v", err)
		}
		given++
	}
	if given != 3 || len(events) <= 3 {
		t.Errorf("the scan gave %d events of %d, want its limit's 3", given, len(events))
	}
}
