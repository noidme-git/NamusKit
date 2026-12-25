package main

import (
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

	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// fakeScanFlag, as the test binary's first argument, has the binary act as a relay's scan (TestMain): it prints the
// events file the rest of the argument names.
const fakeScanFlag = "-fake-scan="

// TestMain runs the tests, or acts as a relay's scan when a test runs the binary as one.
func TestMain(m *testing.M) {
	if len(os.Args) > 1 && strings.HasPrefix(os.Args[1], fakeScanFlag) {
		os.Exit(fakeScan(strings.TrimPrefix(os.Args[1], fakeScanFlag)))
	}
	os.Exit(m.Run())
}

// fakeScan prints the events file at path, one event's JSON on each line, newest first, as a relay's scan prints the
// events it stores, and takes no notice of the filter it's given; it returns its exit code, 1 when it can't.
func fakeScan(path string) int {
	data, err := os.ReadFile(path)
	if err == nil {
		_, err = os.Stdout.Write(data)
	}
	if err != nil {
		return 1
	}
	return 0
}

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
	link := relayLink{live: socket, stored: scan}
	follower, err := link.follower(reportsTo(reportKey), follow.Options{Clock: clock, OnState: func(s follow.State) {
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

// TestARelaysStoredEventsAreReadThroughItsScan: a relay is read through the scan its configuration names, the test
// binary acting as one, which gives the events the relay stores; one whose configuration says it has none gives no
// stored source, so its socket gives them.
func TestARelaysStoredEventsAreReadThroughItsScan(t *testing.T) {
	stored := []nostr.Event{
		{ID: fmt.Sprintf("%064x", 2), PubKey: fmt.Sprintf("%064x", 9), CreatedAt: start.Unix(), Kind: 1059,
			Tags: [][]string{{"p", fmt.Sprintf("%064x", 8)}}, Content: "a", Sig: fmt.Sprintf("%0128x", 1)},
		{ID: fmt.Sprintf("%064x", 1), PubKey: fmt.Sprintf("%064x", 9), CreatedAt: start.Unix() - 60, Kind: 1059,
			Tags: [][]string{{"p", fmt.Sprintf("%064x", 8)}}, Content: "b", Sig: fmt.Sprintf("%0128x", 1)},
	}
	var lines strings.Builder
	for _, event := range stored {
		line, err := json.Marshal(event)
		if err != nil {
			t.Fatal(err)
		}
		lines.Write(append(line, '\n'))
	}
	events := filepath.Join(t.TempDir(), "events.jsonl")
	if err := os.WriteFile(events, []byte(lines.String()), 0o600); err != nil {
		t.Fatal(err)
	}
	binary, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	clock := testkit.NewManualClock(start)
	link, err := relayConfig{URL: "ws://[::1]:7777/", MaxMessage: 1 << 16,
		Scan: []string{binary, fakeScanFlag + events}}.link(clock)
	if err != nil {
		t.Fatalf("link: %v", err)
	}
	if link.stored == nil {
		t.Fatal("a relay with a scan has no stored source")
	}
	read, err := link.stored.Events(context.Background(), nostr.Filter{Kinds: []nostr.Kind{1059}}, false)
	if err != nil {
		t.Fatalf("the scan's read: %v", err)
	}
	var got []string
	for event, err := range read {
		if err != nil {
			t.Fatalf("the scan's read: %v", err)
		}
		got = append(got, event.ID)
	}
	if want := []string{stored[0].ID, stored[1].ID}; !slices.Equal(got, want) {
		t.Errorf("the stored read gave %d events, want the scan's %d, in its order", len(got), len(want))
	}

	socketOnly, err := relayConfig{URL: "ws://[::1]:7777/", MaxMessage: 1 << 16, SocketOnly: true}.link(clock)
	if err != nil {
		t.Fatalf("link: %v", err)
	}
	if socketOnly.live == nil || socketOnly.stored != nil {
		t.Errorf("a relay with no scan: live %v, stored %v; want its socket alone", socketOnly.live, socketOnly.stored)
	}
}

// TestTheRelaySaysHowItsStoredEventsAreRead: a relay names its URL, its message limit, and how its stored events are
// read: through its scan, the binary at an absolute path, or, where the configuration says the relay has none, over
// its socket too; never both, and never neither, so a configuration that forgets the scan is refused rather than read
// over the socket.
func TestTheRelaySaysHowItsStoredEventsAreRead(t *testing.T) {
	scan := []string{"/usr/local/bin/relay", "--config=/etc/relay/relay.conf", "scan"}
	reached := relayConfig{URL: "ws://[::1]:7777/", MaxMessage: 131072}
	with := func(change func(*relayConfig)) relayConfig {
		c := reached
		change(&c)
		return c
	}
	for _, c := range []relayConfig{with(func(c *relayConfig) { c.Scan = scan }),
		with(func(c *relayConfig) { c.SocketOnly = true })} {
		var refusals strict.Collector
		if c.check("$.relay", &refusals); refusals.Err() != nil {
			t.Errorf("check refused %+v: %v", c, refusals.Err())
		}
	}
	tests := []struct {
		name    string
		relay   relayConfig
		path    string
		problem strict.Problem
	}{
		{"neither a scan nor socketOnly", reached, "$.relay.scan", noScan},
		{"a scan and socketOnly", with(func(c *relayConfig) { c.Scan, c.SocketOnly = scan, true }),
			"$.relay.socketOnly", scanAndSocketOnly},
		{"a scan's binary on a relative path", with(func(c *relayConfig) { c.Scan = []string{"relay", "scan"} }),
			"$.relay.scan[0]", scanNotAbsolute},
		{"no url", with(func(c *relayConfig) { c.URL, c.Scan = "", scan }), "$.relay.url", noRelayURL},
		{"no message limit", with(func(c *relayConfig) { c.MaxMessage, c.Scan = 0, scan }), "$.relay.maxMessage",
			noMaxMessage},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			var collected strict.Collector
			tc.relay.check("$.relay", &collected)
			var refusals strict.Errors
			if err := collected.Err(); !errors.As(err, &refusals) || len(refusals) != 1 ||
				refusals[0].Path != tc.path || refusals[0].Problem != tc.problem {
				t.Fatalf("check = %v, want %q at %s", err, tc.problem, tc.path)
			}
		})
	}
}
