package main

import (
	"bytes"
	"context"
	"encoding/json"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/counts"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/watch"
	"github.com/noidme-git/NamusKit/relay/watchstore"
)

// instanceFor is an instance file that names the secrets scope gives, by the paths it gives them.
func instanceFor(t *testing.T, secrets map[string]string) string {
	t.Helper()
	named, err := json.Marshal(secrets)
	if err != nil {
		t.Fatal(err)
	}
	return `{"v": 1, "name": "sample", "host": {"provider": "example-cloud", "region": "region-1", "size": "small"},
		"hostnames": ["relay.example.org"],
		"modules": [{"module": "policy", "data": "/var/lib/policy", "profile": "profiles/policy.json"}],
		"secrets": ` + string(named) + `}`
}

// TestRunRefusesWhatItCantRun: the matcher exits 2, with its usage, for arguments it doesn't take, and 1, saying
// where, for a configuration, an instance or a profile it refuses, before it listens.
func TestRunRefusesWhatItCantRun(t *testing.T) {
	scope := profileFolder(t, editedProfile(t, `"#secret:push-request-label"`, `"test-push/v1/request"`), nil)
	folder := filepath.Dir(filepath.FromSlash(scope.Profile))
	dir := testkit.TempDir(t, map[string]string{
		"refused.json":  `{"v": 1, "listen": ":8091"}`,
		"instance.json": instanceFor(t, scope.Secrets),
		"matcher.json": `{"v": 1, "listen": "[::1]:0", "origin": "https://relay.example.org",
			"profile": "` + filepath.ToSlash(filepath.Join(folder, "profile.json")) + `", "state": "` +
			filepath.ToSlash(t.TempDir()) + `", "control": "/run/area-matcher/control.sock",
			"relay": {` + reachedRelay + `, ` + relayScan + `}}`,
	})
	configFile, refused := filepath.Join(dir, "matcher.json"), filepath.Join(dir, "refused.json")
	instance := filepath.Join(dir, "instance.json")
	tests := []struct {
		name string
		args []string
		code int
		says string
	}{
		{"no arguments", nil, 2, "-config is required"},
		{"no instance", []string{"-config", configFile}, 2, "-instance is required"},
		{"a flag it doesn't take", []string{"-config", configFile, "-instance", instance, "-verbose"}, 2,
			"flag provided but not defined"},
		{"an argument that isn't a flag", []string{"-config", configFile, "-instance", instance, "now"}, 2,
			"an argument that isn't a flag"},
		{"a configuration it refuses", []string{"-config", refused, "-instance", instance}, 1,
			"the configuration is refused: $.origin: " + string(config.BadOrigin)},
		{"an instance it can't read", []string{"-config", configFile, "-instance", filepath.Join(dir, "none.json")}, 1,
			"none.json"},
		{"a profile it refuses", []string{"-config", configFile, "-instance", instance}, 1,
			"the profile is refused: $.push.labels.request: " + string(config.BadSecret)},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			var stderr bytes.Buffer
			if code := run(context.Background(), tc.args, &stderr); code != tc.code {
				t.Fatalf("run exited %d, want %d; it said %q", code, tc.code, stderr.String())
			}
			if !strings.Contains(stderr.String(), tc.says) {
				t.Errorf("run said %q, want it to say %q", stderr.String(), tc.says)
			}
			if tc.code == 2 && !strings.Contains(stderr.String(), usage) {
				t.Errorf("run said %q, want its usage", stderr.String())
			}
			if strings.Contains(stderr.String(), "test-push/v1/request") {
				t.Errorf("run said %q, which repeats the profile's value", stderr.String())
			}
		})
	}
}

// stepClock is a clock whose timers fire only when the test sends their time, and that says how long each wait is.
type stepClock struct {
	asked chan time.Duration
	fire  chan time.Time
}

func (c stepClock) Now() time.Time { return time.Unix(testStart, 0) }

func (c stepClock) After(d time.Duration) <-chan time.Time {
	c.asked <- d
	return c.fire
}

// TestEndedWatchesAreDroppedEachMinute: each minute, the matcher drops the watches that have ended, and is told
// which.
func TestEndedWatchesAreDroppedEachMinute(t *testing.T) {
	clock := testkit.NewManualClock(time.Unix(testStart, 0))
	store, err := watchstore.Open(watchstore.Options{Dir: t.TempDir(), Name: watchesJournal,
		Limits: watchstore.DefaultLimits(), Now: clock.Now})
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	key := watch.Key{Owner: alice().PublicKey(), ID: "saved-1"}
	ending := watch.Watch{Cells: []string{"tdr1v"}, Kinds: []nostr.Kind{30402}, Pass: []byte{1},
		Expires: clock.Now().Add(10 * time.Second)}
	if err := store.Put(key, ending); err != nil {
		t.Fatal(err)
	}
	clock.Advance(time.Minute)

	steps := stepClock{asked: make(chan time.Duration, 4), fire: make(chan time.Time)}
	ended := make(chan []watch.Key, 1)
	ctx, stop := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		defer close(done)
		expire(ctx, store, steps, func(keys []watch.Key) { ended <- keys })
	}()
	if wait := <-steps.asked; wait != time.Minute {
		t.Errorf("the matcher waits %v between expiries, want a minute", wait)
	}
	steps.fire <- clock.Now()
	if keys := <-ended; !slices.Equal(keys, []watch.Key{key}) {
		t.Errorf("the expiry dropped %v, want the watch that ended", keys)
	}
	if _, _, found := store.Get(key); found {
		t.Error("the store keeps the watch that ended")
	}
	stop()
	<-done
}

// TestTheMatchersCountsHaveNamesCountsTakes: every outcome the matcher counts has a name package counts takes, each
// once, so the matcher starts.
func TestTheMatchersCountsHaveNamesCountsTakes(t *testing.T) {
	clock := testkit.NewManualClock(time.Unix(testStart, 0))
	if _, err := counts.New("area-matcher", countNames(), clock, func(string) {}); err != nil {
		t.Errorf("counts refuses the matcher's names %v: %v", countNames(), err)
	}
}
