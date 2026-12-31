package main

import (
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"path/filepath"
	"reflect"
	"regexp"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/pushenv"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// FuzzReadConfig reads any file as the matcher's configuration, and holds readConfig to what every loader promises
// (testkit.CheckLoad), and a configuration it takes to this matcher's rules: its version, an address to listen on, an
// origin and a relay their own packages take, the profile, the state and the control socket at absolute paths, kinds
// that are each a listing's and given once, and every bound on the watches and on a client above zero. Its seeds hold
// every configuration a unit test reads.
func FuzzReadConfig(f *testing.F) {
	path := filepath.Join(f.TempDir(), "area-matcher.json")
	testkit.CheckSeeds(f, f.Name())
	f.Fuzz(func(t *testing.T, given []byte) {
		c, isTaken := testkit.CheckLoad(t, path, given, readConfig)
		if !isTaken {
			return
		}
		var parts strict.Collector
		c.Relay.Check("$.relay", &parts)
		c.Limits.Limits.Check("$.limits", &parts)
		if c.V != 1 || c.Listen == "" || !config.IsOrigin(c.Origin) || parts.Err() != nil ||
			!filepath.IsAbs(c.Profile) || !config.IsAbsolutePath(c.State) || !config.IsAbsolutePath(c.Control) {
			t.Errorf("took the configuration %+v, whose parts refuse %v", c, parts.Err())
		}
		kinds := map[nostr.Kind]bool{}
		for _, kind := range c.Kinds {
			if kind < 30000 || kind > 39999 || kinds[kind] {
				t.Errorf("took the kinds %v", c.Kinds)
			}
			kinds[kind] = true
		}
		if len(kinds) == 0 || c.Store.MaxPerOwner < 1 || c.Store.MaxWatches < 1 || c.Limits.BodyBytes < 1 ||
			c.Limits.CredentialAge < 1 || c.Limits.MaxRemembered < 1 {
			t.Errorf("took the kinds %v, the store's bounds %+v and a client's %+v", c.Kinds, c.Store, c.Limits)
		}
	})
}

// alertTemplates are the names of the templates of set, a push template set, that an alert fills, as readTemplate's
// doc says, read with encoding/json, apart from the code: those whose values are one id and one count, that ask for
// no thread ID, and whose collapse prefix, when they ask for a collapse ID, leaves room for an alert ID in 64 bytes.
func alertTemplates(t testing.TB, set string) map[string]bool {
	t.Helper()
	var document struct {
		Templates []struct {
			Name   string `json:"name"`
			Values []struct {
				Kind string `json:"kind"`
			} `json:"values"`
			Thread, Collapse struct {
				Rule   string `json:"rule"`
				Prefix string `json:"prefix"`
			}
		} `json:"templates"`
	}
	if err := json.Unmarshal([]byte(set), &document); err != nil {
		t.Fatal(err)
	}
	names := map[string]bool{}
	for _, template := range document.Templates {
		kinds := make([]string, 0, 2)
		for _, value := range template.Values {
			kinds = append(kinds, value.Kind)
		}
		slices.Sort(kinds)
		names[template.Name] = slices.Equal(kinds, []string{"count", "id"}) && template.Thread.Rule != "asked" &&
			(template.Collapse.Rule != "asked" || len(template.Collapse.Prefix) <= 64-22)
	}
	return names
}

// FuzzLoadProfile loads any profile, with the keys testkit.PlantKeys plants in it, beside the files the unit tests'
// profiles name and a set package push refuses, as the matcher loads its own, and holds loadProfile to its doc: the
// same result each time; a refusal that says where in the profile, within strict's bounds when it's strict's
// (testkit.CheckRefusal), and repeats neither a key in the profile nor the one in a secret's file, with no profile; and
// a profile it takes, which holds no key, of this matcher's version, that posts to the URL it gives, one a program may
// send to, under the key ID it gives, sealed to the key its secret's file holds, by a template of the set beside it
// that an alert fills (alertTemplates), and within limits package watch takes. Its seeds hold every profile a unit
// table loads.
func FuzzLoadProfile(f *testing.F) {
	sample := sampleProfile(f)
	testkit.CheckSeeds(f, f.Name(), []byte(sample),
		[]byte(strings.Replace(sample, "@listings.json", "@broken.json", 1)),
		[]byte(strings.Replace(sample, "@listings.json", "@none.json", 1)),
		[]byte(strings.Replace(sample, "#secret:push-relay-key", "#secret:push-answer-label", 1)),
	)
	load := loadProfile(profileFolder(f, sample, map[string]string{"broken.json": `{"v": 1}`}))
	templates, key := alertTemplates(f, listingsSet(f)), testServerKey()
	keyText := hex.EncodeToString(key.Key[:])
	f.Fuzz(func(t *testing.T, given []byte) {
		planted := testkit.PlantKeys(given)
		p, err := load(planted)
		again, errAgain := load(planted)
		if !reflect.DeepEqual(again, p) || fmt.Sprint(errAgain) != fmt.Sprint(err) {
			t.Fatalf("loaded once as %+v, %v; then as %+v, %v", p, err, again, errAgain)
		}
		if err != nil {
			if _, isStrict := errors.AsType[strict.Errors](err); isStrict {
				testkit.CheckRefusal(t, err)
			}
			if !strings.HasPrefix(err.Error(), "$") || strings.Contains(err.Error(), keyText) ||
				!reflect.DeepEqual(p, profile{}) {
				t.Errorf("refused with %v, giving %+v", err, p)
			}
			return
		}
		if testkit.ReadJSON(planted).HoldsKey() {
			t.Error("loaded a profile with a key written in it")
		}
		var document struct {
			V    int
			Push struct {
				URL      string
				KeyID    uint8
				Template string
			}
		}
		if err := json.Unmarshal(planted, &document); err != nil {
			t.Fatalf("encoding/json refuses a profile it took: %v", err)
		}
		to := p.push
		if document.V != 1 || to.url != document.Push.URL || !config.IsServiceURL(to.url) ||
			to.key.ID != document.Push.KeyID || to.key.Key != key.Key || to.template.name != document.Push.Template ||
			!templates[to.template.name] || p.limits.Check() != nil {
			t.Errorf("took %+v for the profile %s", p, planted)
		}
		envelope, err := pushenv.New(to.labels)
		if err != nil {
			t.Fatalf("took labels no envelope is bound to: %v", err)
		}
		if _, err := envelope.Seal([]byte("{}"), pushenv.RequestID{}, to.key); err != nil {
			t.Errorf("took a push relay no request seals to: %v", err)
		}
	})
}

// FuzzWatchID reads any request target as a watch's path, and holds watchID to its doc, as a regular expression over
// the target and with net/url's own reading of its path: it takes the watches' path and then one segment, each percent
// sign in it followed by two hex digits, with no slash, query or fragment, and gives the text the segment encodes.
// Its seeds hold every target a unit test sends.
func FuzzWatchID(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(), []byte("/watch/v1/saved%2"), []byte("/watch/v1/%2Fsaved%20%25"))
	onePath := regexp.MustCompile(`^/watch/v1/([^/?#%]|%[0-9A-Fa-f]{2})+$`)
	f.Fuzz(func(t *testing.T, given []byte) {
		target := string(given)
		id, isWatch := watchID(target)
		if isWatch != onePath.MatchString(target) {
			t.Fatalf("watchID(%q) = %q, %v", target, id, isWatch)
		}
		if parsed, err := url.ParseRequestURI(target); isWatch && err == nil && parsed.Path != "/watch/v1/"+id {
			t.Errorf("watchID(%q) = %q; net/url reads the path %q", target, id, parsed.Path)
		}
	})
}
