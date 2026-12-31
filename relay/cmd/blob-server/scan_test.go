package main

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/strict"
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

// TestAConfiguredRelayIsReadThroughItsScan: a namespace opened from its configuration reads its relay's stored events
// through the scan the configuration names: a sweep reads the events the scan prints, keeps the blob one of them
// names, and deletes the blob none names, while its relay's socket, which no read could reach, is never read.
func TestAConfiguredRelayIsReadThroughItsScan(t *testing.T) {
	const orphanAfter = 48 * time.Hour
	dir := t.TempDir()
	binary, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	// Photos served at once, as the server is given no classifier to check them.
	profilePath := filepath.Join(dir, "photos.json")
	writeFile(t, profilePath, `{"v": 1,
		"rules": {"types": ["image/jpeg"], "maxBytes": 1048576, "maxPixels": 4194304, "maxSide": 4096},
		"safety": {"servePending": true}, "retention": {"orphanAfter": "2d"}, "uploaders": "any",
		"auth": {"maxLife": "10m"},
		"quota": {"allowances": [{"scope": "net64", "bytesPerDay": 67108864, "blobsPerDay": 100}]}}`)
	bansPath := filepath.Join(dir, "bans")
	if err := os.WriteFile(bansPath, nil, 0o600); err != nil {
		t.Fatal(err)
	}
	kept, unnamed := photo(t, 71), photo(t, 72)
	listing, err := alice.Sign(context.Background(), nostr.Event{CreatedAt: start.Add(-time.Hour).Unix(), Kind: 1,
		Content: "a listing", Tags: [][]string{{"image", "https://" + host + "/" + hashOf(kept) + ".jpg"}}})
	if err != nil {
		t.Fatal(err)
	}
	line, err := json.Marshal(listing)
	if err != nil {
		t.Fatal(err)
	}
	events := filepath.Join(dir, "events.jsonl")
	writeFile(t, events, string(line))
	// The socket's host is a name, which a ws:// read refuses before it dials, so a read there fails at once.
	namespace := namespaceConfig{Name: "photos", Hosts: []string{host}, Store: filepath.Join(dir, "store"),
		Profile: profilePath, Bans: bansPath, Drafts: filepath.Join(dir, "drafts"),
		Control: filepath.Join(dir, "photos.sock"), Relay: &relaylink.Config{URL: "ws://relay.example.org/",
			MaxMessage: 1 << 16, Scan: []string{binary, fakeScanFlag + events}}}
	clock := newWatchedClock()
	s, closers, err := openSite(namespace, clock, newRuleChecks(), (&lines{}).write)
	t.Cleanup(func() {
		for _, closeOne := range closers {
			_ = closeOne()
		}
	})
	if err != nil {
		t.Fatalf("openSite: %v", err)
	}
	photos := &space{store: s.store, index: s.index}
	keptHash := photos.hold(t, kept, "image/jpeg", alice.PublicKey(), nil)
	unnamedHash := photos.hold(t, unnamed, "image/jpeg", alice.PublicKey(), nil)

	clock.Advance(orphanAfter)
	// A read that fails waits on the clock to try again, which this test never moves, so a sweep that read the socket
	// would wait for this guard.
	sweeping, stop := context.WithTimeout(context.Background(), 10*time.Second)
	defer stop()
	if err := s.sweeper.Sweep(sweeping); err != nil {
		t.Fatalf("the sweep didn't read the relay whole: %v", err)
	}
	if !photos.holds(keptHash) || photos.holds(unnamedHash) {
		t.Errorf("after the orphan clock, the blob the scan's event names is held: %t, and the one no event names: "+
			"%t; want only the first", photos.holds(keptHash), photos.holds(unnamedHash))
	}
}

// TestReadConfigChecksTheRelay: a namespace's relay names its URL, its message limit, and how its stored events are
// read: through its scan, the binary at an absolute path, or, where the configuration says the relay has none, over
// its socket too; never both, and never neither, so a configuration that forgets the scan is refused rather than read
// over the socket.
func TestReadConfigChecksTheRelay(t *testing.T) {
	const (
		reached = `"url": "ws://[::1]:7777/", "maxMessage": 131072`
		scan    = `"scan": ["/usr/local/bin/relay", "--config=/etc/relay/relay.conf", "scan"]`
	)
	read := func(relay string) (serverConfig, error) {
		path := filepath.Join(t.TempDir(), "blob-server.json")
		writeSeeded(t, "FuzzReadConfig", path, `{"v": 1, "listen": ":8080", "namespaces": [{"name": "photos", `+
			`"hosts": ["`+host+`"], "store": "/srv/blobs/photos", "profile": "photos.json", "bans": "/srv/relay/bans", `+
			`"drafts": "/srv/relay/drafts", "control": "/run/relay/photos.sock", "relay": {`+relay+`}}]}`)
		return readConfig(path)
	}
	for _, relay := range []string{reached + ", " + scan, reached + `, "socketOnly": true`} {
		if _, err := read(relay); err != nil {
			t.Errorf("readConfig refused the relay {%s}: %v", relay, err)
		}
	}
	tests := []struct {
		name    string
		relay   string
		path    string
		problem strict.Problem
	}{
		{"neither a scan nor socketOnly", reached, "$.namespaces[0].relay.scan", relaylink.NoScan},
		{"a scan and socketOnly", reached + ", " + scan + `, "socketOnly": true`, "$.namespaces[0].relay.socketOnly",
			relaylink.ScanAndSocketOnly},
		{"a scan's binary on a relative path", reached + `, "scan": ["relay", "scan"]`,
			"$.namespaces[0].relay.scan[0]", relaylink.ScanNotAbsolute},
		{"no url", `"maxMessage": 131072, ` + scan, "$.namespaces[0].relay.url", relaylink.NoURL},
		{"no message limit", `"url": "ws://[::1]:7777/", ` + scan, "$.namespaces[0].relay.maxMessage",
			relaylink.NoMaxMessage},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			_, err := read(tc.relay)
			var refusals strict.Errors
			if !errors.As(err, &refusals) || len(refusals) != 1 || refusals[0].Path != tc.path ||
				refusals[0].Problem != tc.problem {
				t.Fatalf("readConfig = %v, want %q at %s", err, tc.problem, tc.path)
			}
		})
	}
}
