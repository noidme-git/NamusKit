package main

import (
	"encoding/json"
	"maps"
	"os"
	"testing"
	"testing/fstest"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// start is when every test's clock starts: after every test listing was published, and before any expires.
var start = time.Date(2026, time.March, 1, 0, 0, 0, 0, time.UTC)

// about is the test instance's account of its search relay, as its NIP-11 document gives it.
var about = &instance.NIP11{Name: "Search", Description: "Finds listings.", Contact: "mailto:operator@example.org"}

// testKeyer is a keyer of the read budget's buckets with a salt of the test's own.
func testKeyer(t *testing.T) ratelimit.Keyer {
	t.Helper()
	keyer, err := ratelimit.NewKeyer(testkit.Random("search budget"))
	if err != nil {
		t.Fatal(err)
	}
	return keyer
}

// readTestdata reads a file of testdata, failing the test when it can't.
func readTestdata(t *testing.T, name string) []byte {
	t.Helper()
	data, err := os.ReadFile("testdata/" + name)
	if err != nil {
		t.Fatal(err)
	}
	return data
}

// testFiles are the test profile's folder: the profile, search.json, and the catalogue beside it.
func testFiles(t *testing.T) fstest.MapFS {
	t.Helper()
	return fstest.MapFS{
		"search.json":    {Data: readTestdata(t, "search.json")},
		"catalogue.json": {Data: readTestdata(t, "catalogue.json")},
	}
}

// newTestOpener is an opener of the profile search.json in files, on clock.
func newTestOpener(files fstest.MapFS, clock *testkit.ManualClock) opener {
	return opener{files: files, scope: config.Scope{Profile: "search.json"}, about: about, now: clock.Now}
}

// testProfile is the test profile as a JSON object, for a test to change.
func testProfile(t *testing.T) map[string]any {
	t.Helper()
	var profile map[string]any
	if err := json.Unmarshal(readTestdata(t, "search.json"), &profile); err != nil {
		t.Fatal(err)
	}
	return profile
}

// budgetProfile is the test profile with the read budget's limits limits gives, over the rest of its own budget: a
// maxLimit of 3 and a filtersPerRequest of 10, which a profile must give.
func budgetProfile(t *testing.T, limits map[string]any) map[string]any {
	t.Helper()
	edited := testProfile(t)
	maps.Copy(edited["budget"].(map[string]any), limits)
	return edited
}

// written is v as JSON, failing the test when it can't be.
func written(t *testing.T, v any) []byte {
	t.Helper()
	data, err := json.Marshal(v)
	if err != nil {
		t.Fatal(err)
	}
	return data
}

// profileText is edited as a profile's file, for a test to load, once the seeds of FuzzProfile hold it.
func profileText(t *testing.T, edited map[string]any) []byte {
	t.Helper()
	text := written(t, edited)
	testkit.CheckSeeds(t, "FuzzProfile", text)
	return text
}

// rawOf is the event whose JSON is data, with it, as a follower hands an event on (follow.Raw), failing the test when
// nostr can't read it.
func rawOf(t *testing.T, data []byte) follow.Raw {
	t.Helper()
	event, err := nostr.ParseEvent(data)
	if err != nil {
		t.Fatal(err)
	}
	return follow.Raw{Event: event, JSON: data}
}
