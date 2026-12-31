package main

import (
	"errors"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/httpserver"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/watchstore"
)

// The parts of a configuration the tests build theirs from: the relay, reached and read through its scan.
const (
	reachedRelay = `"url": "ws://[::1]:7777/", "maxMessage": 131072`
	relayScan    = `"scan": ["/usr/local/bin/relay", "--config=/etc/relay/relay.conf", "scan"]`
)

// minimalConfig is the smallest configuration the matcher takes: every other value keeps its default.
const minimalConfig = `{"v": 1, "listen": "[::1]:8091", "origin": "https://relay.example.org",
	"profile": "profile.json", "state": "/var/lib/area-matcher", "control": "/run/area-matcher/control.sock",
	"relay": {` + reachedRelay + `, ` + relayScan + `}}`

// readConfigText writes text as a configuration file in a new folder and reads it, as the matcher does, once the seeds
// of FuzzReadConfig hold text; it returns the folder too.
func readConfigText(t *testing.T, text string) (matcherConfig, string, error) {
	t.Helper()
	testkit.CheckSeeds(t, "FuzzReadConfig", []byte(text))
	dir := testkit.TempDir(t, map[string]string{"area-matcher.json": text})
	c, err := readConfig(filepath.Join(dir, "area-matcher.json"))
	return c, dir, err
}

// TestReadConfigKeepsTheDefaults: a configuration that gives only what it must reads as it's written, its profile
// beside it, and keeps a default for each value it leaves out: NIP-99's listings, watchstore's bounds, and the API's.
func TestReadConfigKeepsTheDefaults(t *testing.T) {
	got, dir, err := readConfigText(t, minimalConfig)
	if err != nil {
		t.Fatalf("readConfig refused the minimal configuration: %v", err)
	}
	defaults := watchstore.DefaultLimits()
	want := matcherConfig{V: 1, Listen: "[::1]:8091", Origin: "https://relay.example.org",
		Profile: filepath.Join(dir, "profile.json"), State: "/var/lib/area-matcher",
		Control: "/run/area-matcher/control.sock", Kinds: []nostr.Kind{30402},
		Relay: relaylink.Config{URL: "ws://[::1]:7777/", MaxMessage: 131072,
			Scan: []string{"/usr/local/bin/relay", "--config=/etc/relay/relay.conf", "scan"}},
		Store: storeConfig{MaxPerOwner: defaults.MaxPerOwner, MaxWatches: defaults.MaxWatches},
		Limits: serverLimits{Limits: httpserver.Limits{ReadHeader: config.Duration(10 * time.Second),
			Read: config.Duration(30 * time.Second), Write: config.Duration(30 * time.Second),
			Idle: config.Duration(2 * time.Minute), HeaderBytes: 16384}, BodyBytes: 65536,
			CredentialAge: config.Duration(time.Minute), MaxRemembered: 10_000}}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("the minimal configuration reads as\n%+v\nwant\n%+v", got, want)
	}
}

// TestReadConfigTakesEachValue: each value a configuration gives is the matcher's, and an absolute profile path is
// kept as it is.
func TestReadConfigTakesEachValue(t *testing.T) {
	got, _, err := readConfigText(t, `{"v": 1, "listen": ":8091", "origin": "https://watch.example.org:8443",
		"profile": "/etc/area-matcher/profile.json", "state": "/srv/area-matcher",
		"control": "/srv/area-matcher/control/socket", "kinds": [30402, 30403],
		"relay": {`+reachedRelay+`, "socketOnly": true},
		"store": {"maxPerOwner": 4, "maxWatches": 50},
		"limits": {"readHeader": "5s", "read": "20s", "write": "15s", "idle": "1m", "headerBytes": 8192,
			"bodyBytes": 32768, "credentialAge": "90s", "maxRemembered": 500}}`)
	if err != nil {
		t.Fatalf("readConfig refused the configuration: %v", err)
	}
	want := matcherConfig{V: 1, Listen: ":8091", Origin: "https://watch.example.org:8443",
		Profile: "/etc/area-matcher/profile.json", State: "/srv/area-matcher",
		Control: "/srv/area-matcher/control/socket", Kinds: []nostr.Kind{30402, 30403},
		Relay: relaylink.Config{URL: "ws://[::1]:7777/", MaxMessage: 131072, SocketOnly: true},
		Store: storeConfig{MaxPerOwner: 4, MaxWatches: 50},
		Limits: serverLimits{Limits: httpserver.Limits{ReadHeader: config.Duration(5 * time.Second),
			Read: config.Duration(20 * time.Second), Write: config.Duration(15 * time.Second),
			Idle: config.Duration(time.Minute), HeaderBytes: 8192}, BodyBytes: 32768,
			CredentialAge: config.Duration(90 * time.Second), MaxRemembered: 500}}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("the configuration reads as\n%+v\nwant\n%+v", got, want)
	}
}

// TestReadConfigIsRefused: a configuration that breaks a rule is refused where it breaks it.
func TestReadConfigIsRefused(t *testing.T) {
	tests := []struct {
		name    string
		from    string
		to      string
		path    string
		problem strict.Problem
	}{
		{"another version", `"v": 1`, `"v": 2`, "$.v", unknownVersion},
		{"no address to listen on", `"listen": "[::1]:8091",`, ``, "$.listen", noListen},
		{"an origin in clear", `"https://relay.example.org"`, `"http://relay.example.org"`, "$.origin", config.BadOrigin},
		{"an origin with a path", `"https://relay.example.org"`, `"https://relay.example.org/watch/v1"`, "$.origin",
			config.BadOrigin},
		{"an origin with a port and no host", `"https://relay.example.org"`, `"https://:443"`, "$.origin",
			config.BadOrigin},
		{"no profile", `"profile": "profile.json",`, ``, "$.profile", noProfile},
		{"a state folder by a relative path", `"/var/lib/area-matcher"`, `"state"`, "$.state", stateNotAbsolute},
		{"no control socket", `"control": "/run/area-matcher/control.sock",`, ``, "$.control", controlNotAbsolute},
		{"a control socket by a relative path", `"/run/area-matcher/control.sock"`, `"control.sock"`, "$.control",
			controlNotAbsolute},
		{"no kinds", `"state": "/var/lib/area-matcher",`, `"state": "/var/lib/area-matcher", "kinds": [],`,
			"$.kinds", noKinds},
		{"a kind that isn't a listing's", `"state": "/var/lib/area-matcher",`,
			`"state": "/var/lib/area-matcher", "kinds": [30402, 1],`, "$.kinds[1]", notListingKind},
		{"a kind given twice", `"state": "/var/lib/area-matcher",`,
			`"state": "/var/lib/area-matcher", "kinds": [30402, 30402],`, "$.kinds[1]", kindTwice},
		{"no watches for an owner", `"state": "/var/lib/area-matcher",`,
			`"state": "/var/lib/area-matcher", "store": {"maxPerOwner": 0},`, "$.store.maxPerOwner", badStoreLimits},
		{"a body of no bytes", `"state": "/var/lib/area-matcher",`,
			`"state": "/var/lib/area-matcher", "limits": {"bodyBytes": 0},`, "$.limits.bodyBytes", notAboveZero},
		{"credentials of no age", `"state": "/var/lib/area-matcher",`,
			`"state": "/var/lib/area-matcher", "limits": {"credentialAge": "0s"},`, "$.limits.credentialAge",
			notAboveZero},
		{"no wait for a header", `"state": "/var/lib/area-matcher",`,
			`"state": "/var/lib/area-matcher", "limits": {"readHeader": "0s"},`, "$.limits.readHeader",
			httpserver.Unbounded},
		{"a key where a value goes", `"listen": "[::1]:8091"`, `"listen": "` + strings.Repeat("ab", 32) + `"`,
			"$.listen", config.InlineKey},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if !strings.Contains(minimalConfig, tc.from) {
				t.Fatalf("the minimal configuration has no %q", tc.from)
			}
			_, _, err := readConfigText(t, strings.Replace(minimalConfig, tc.from, tc.to, 1))
			refusals, isRefusal := errors.AsType[strict.Errors](err)
			if !isRefusal || len(refusals) != 1 || refusals[0].Path != tc.path || refusals[0].Problem != tc.problem {
				t.Fatalf("readConfig = %v, want %q at %s", err, tc.problem, tc.path)
			}
		})
	}
}

// TestReadConfigChecksTheRelay: the relay names its URL, its message limit, and how its stored listings are read:
// through its scan, the binary at an absolute path, or, where the configuration says the relay has none, over its
// socket too; never both, and never neither, so a configuration that forgets the scan is refused rather than read
// over the socket, where a crowded second is cut short.
func TestReadConfigChecksTheRelay(t *testing.T) {
	withRelay := func(relay string) string {
		return strings.Replace(minimalConfig, `"relay": {`+reachedRelay+`, `+relayScan+`}`, `"relay": {`+relay+`}`, 1)
	}
	for _, relay := range []string{reachedRelay + ", " + relayScan, reachedRelay + `, "socketOnly": true`} {
		if _, _, err := readConfigText(t, withRelay(relay)); err != nil {
			t.Errorf("readConfig refused the relay {%s}: %v", relay, err)
		}
	}
	tests := []struct {
		name    string
		relay   string
		path    string
		problem strict.Problem
	}{
		{"neither a scan nor socketOnly", reachedRelay, "$.relay.scan", relaylink.NoScan},
		{"a scan and socketOnly", reachedRelay + ", " + relayScan + `, "socketOnly": true`, "$.relay.socketOnly",
			relaylink.ScanAndSocketOnly},
		{"a scan's binary on a relative path", reachedRelay + `, "scan": ["relay", "scan"]`, "$.relay.scan[0]",
			relaylink.ScanNotAbsolute},
		{"no url", `"maxMessage": 131072, ` + relayScan, "$.relay.url", relaylink.NoURL},
		{"no message limit", `"url": "ws://[::1]:7777/", ` + relayScan, "$.relay.maxMessage", relaylink.NoMaxMessage},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			_, _, err := readConfigText(t, withRelay(tc.relay))
			refusals, isRefusal := errors.AsType[strict.Errors](err)
			if !isRefusal || len(refusals) != 1 || refusals[0].Path != tc.path || refusals[0].Problem != tc.problem {
				t.Fatalf("readConfig = %v, want %q at %s", err, tc.problem, tc.path)
			}
		})
	}
}
