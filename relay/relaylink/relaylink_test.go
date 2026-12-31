package relaylink

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// start is when the tests' clocks start.
var start = time.Date(2026, 12, 25, 9, 0, 0, 0, time.UTC)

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
	link, err := Config{URL: "ws://[::1]:7777/", MaxMessage: 1 << 16,
		Scan: []string{binary, fakeScanFlag + events}}.Open(clock)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	if link.Stored == nil {
		t.Fatal("a relay with a scan has no stored source")
	}
	read, err := link.Stored.Events(context.Background(), nostr.Filter{Kinds: []nostr.Kind{1059}}, false)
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

	socketOnly, err := Config{URL: "ws://[::1]:7777/", MaxMessage: 1 << 16, SocketOnly: true}.Open(clock)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	if socketOnly.Live == nil || socketOnly.Stored != nil {
		t.Errorf("a relay with no scan: live %v, stored %v; want its socket alone", socketOnly.Live, socketOnly.Stored)
	}
}

// TestOpenRefusesARelayItCantRead: Open returns package follow's refusal of a relay with no message limit, and of a
// scan with no binary to run, or one on a path that isn't absolute.
func TestOpenRefusesARelayItCantRead(t *testing.T) {
	clock := testkit.NewManualClock(start)
	for _, c := range []Config{{URL: "ws://[::1]:7777/", SocketOnly: true},
		{URL: "ws://[::1]:7777/", MaxMessage: 1 << 16, Scan: []string{}},
		{URL: "ws://[::1]:7777/", MaxMessage: 1 << 16, Scan: []string{"relay", "scan"}}} {
		if _, err := hook(t, c).Open(clock); !errors.Is(err, follow.ErrOptions) {
			t.Errorf("Open(%+v) = %v, want follow.ErrOptions", c, err)
		}
	}
}

// TestAFollowerReadsStoredEventsThroughTheLinksStoredSource: a follower the link makes reads the relay's stored
// events from the link's stored source, the relay's scan, whatever source its options name, so no follower reads
// them over the socket, which caps a read; a link with no stored source reads them over the socket.
func TestAFollowerReadsStoredEventsThroughTheLinksStoredSource(t *testing.T) {
	event := nostr.Event{ID: fmt.Sprintf("%064x", 1), PubKey: fmt.Sprintf("%064x", 9), CreatedAt: start.Unix(),
		Kind: 1, Tags: [][]string{}}
	tests := []struct {
		name       string
		withScan   bool
		wantSocket bool // whether the socket takes stored reads
	}{
		{"a relay with a scan", true, false},
		{"a relay with none", false, true},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			socket, scan, other := followtest.NewSource(), followtest.NewSource(), followtest.NewSource()
			socket.Store(event)
			scan.Store(event)
			link := Link{Live: socket}
			if tc.withScan {
				link.Stored = scan
			}
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			follower, err := link.Follower(nostr.Filter{Kinds: []nostr.Kind{1}}, follow.Options{
				Clock: testkit.NewManualClock(start), Stored: other, OnState: func(s follow.State) {
					if s == follow.Live {
						cancel()
					}
				}})
			if err != nil {
				t.Fatalf("Follower: %v", err)
			}
			var handed []string
			err = follower.Run(ctx, func(e nostr.Event) error {
				handed = append(handed, e.ID)
				return nil
			})
			if !errors.Is(err, context.Canceled) {
				t.Fatalf("Run = %v, want it stopped once live", err)
			}
			if !slices.Equal(handed, []string{event.ID}) {
				t.Errorf("the follower handed on %d events, want the stored one", len(handed))
			}
			if got := storedReads(socket); (got > 0) != tc.wantSocket {
				t.Errorf("the socket took %d stored reads; want some: %t", got, tc.wantSocket)
			}
			if got := storedReads(other); got != 0 {
				t.Errorf("the options' own stored source took %d reads, want none", got)
			}
		})
	}
}

// TestTheStoredEventsComeFromTheScanOrElseTheSocket: a link reads the relay's stored events from its scan, or from
// its socket for a relay with none; the zero Link reads none.
func TestTheStoredEventsComeFromTheScanOrElseTheSocket(t *testing.T) {
	socket, scan := followtest.NewSource(), followtest.NewSource()
	tests := []struct {
		name string
		link Link
		want follow.Source
	}{
		{"a relay with a scan", Link{Live: socket, Stored: scan}, scan},
		{"a relay with none", Link{Live: socket}, socket},
		{"no relay", Link{}, nil},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if got := tc.link.StoredEvents(); got != tc.want {
				t.Errorf("StoredEvents = %v, want %v", got, tc.want)
			}
		})
	}
}

// storedReads counts the reads of stored events source took.
func storedReads(source *followtest.Source) int {
	reads := 0
	for _, read := range source.Requests() {
		if !read.Live {
			reads++
		}
	}
	return reads
}

// TestTheRelaySaysHowItsStoredEventsAreRead: a relay names its URL, its message limit, and how its stored events are
// read: through its scan, the binary at an absolute path, or, where the configuration says the relay has none, over
// its socket too; never both, and never neither, so a configuration that forgets the scan is refused rather than read
// over the socket.
func TestTheRelaySaysHowItsStoredEventsAreRead(t *testing.T) {
	scan := []string{"/usr/local/bin/relay", "--config=/etc/relay/relay.conf", "scan"}
	reached := Config{URL: "ws://[::1]:7777/", MaxMessage: 131072}
	with := func(change func(*Config)) Config {
		c := reached
		change(&c)
		return c
	}
	for _, c := range []Config{with(func(c *Config) { c.Scan = scan }), with(func(c *Config) { c.SocketOnly = true })} {
		var refusals strict.Collector
		if hook(t, c).Check("$.relay", &refusals); refusals.Err() != nil {
			t.Errorf("Check refused %+v: %v", c, refusals.Err())
		}
	}
	tests := []struct {
		name    string
		relay   Config
		path    string
		problem strict.Problem
	}{
		{"neither a scan nor socketOnly", reached, "$.relay.scan", NoScan},
		{"a scan and socketOnly", with(func(c *Config) { c.Scan, c.SocketOnly = scan, true }), "$.relay.socketOnly",
			ScanAndSocketOnly},
		{"a scan's binary on a relative path", with(func(c *Config) { c.Scan = []string{"relay", "scan"} }),
			"$.relay.scan[0]", ScanNotAbsolute},
		{"no url", with(func(c *Config) { c.URL, c.Scan = "", scan }), "$.relay.url", NoURL},
		{"no message limit", with(func(c *Config) { c.MaxMessage, c.Scan = 0, scan }), "$.relay.maxMessage",
			NoMaxMessage},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			var collected strict.Collector
			hook(t, tc.relay).Check("$.relay", &collected)
			var refusals strict.Errors
			if err := collected.Err(); !errors.As(err, &refusals) || len(refusals) != 1 ||
				refusals[0].Path != tc.path || refusals[0].Problem != tc.problem {
				t.Fatalf("Check = %v, want %q at %s", err, tc.problem, tc.path)
			}
		})
	}
}

// TestADialIsHeldToTheRelaysMessageLimit: the dial options a link's socket and a program's own connections use hold a
// read to the relay's message limit, on the clock given.
func TestADialIsHeldToTheRelaysMessageLimit(t *testing.T) {
	clock := testkit.NewManualClock(start)
	dial := Config{URL: "ws://[::1]:7777/", MaxMessage: 131072, SocketOnly: true}.DialOptions(clock)
	if dial.MaxMessage != 131072 || dial.Clock != clock {
		t.Errorf("DialOptions = %+v, want the message limit and the clock", dial)
	}
}
