package push_test

import (
	"os"
	"reflect"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/push"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// parseSet reads data as push.ParseTemplateSet does, for the unit tests: FuzzParseTemplateSet's seeds hold each
// file it refuses.
func parseSet(t *testing.T, data []byte) (push.TemplateSet, error) {
	t.Helper()
	set, err := push.ParseTemplateSet(data)
	if err != nil {
		testkit.CheckSeeds(t, "FuzzParseTemplateSet", data)
	}
	return set, err
}

// parseProfile reads data as push.ParseAppProfile does, for the unit tests: FuzzParseAppProfile's seeds hold each
// file it refuses.
func parseProfile(t *testing.T, data []byte, scope config.Scope) (push.AppProfile, error) {
	t.Helper()
	profile, err := push.ParseAppProfile(data, scope)
	if err != nil {
		testkit.CheckSeeds(t, "FuzzParseAppProfile", data)
	}
	return profile, err
}

// FuzzParseTemplateSet reads any template set's file, with the keys testkit.PlantKeys plants in it, and holds
// ParseTemplateSet to what it promises: a refusal within strict's bounds that repeats no key (testkit.CheckRefusal),
// and the zero TemplateSet with it. Its seeds hold the neutral template sets and every file a unit table refuses.
func FuzzParseTemplateSet(f *testing.F) {
	for _, file := range []string{messagingFile, listingsFile} {
		data, err := os.ReadFile(file)
		if err != nil {
			f.Fatal(err)
		}
		testkit.CheckSeeds(f, f.Name(), data)
	}
	f.Fuzz(func(t *testing.T, data []byte) {
		set, err := push.ParseTemplateSet(testkit.PlantKeys(data))
		testkit.CheckRefusal(t, err)
		if err != nil && !reflect.DeepEqual(set, push.TemplateSet{}) {
			t.Errorf("refused a template set, giving %+v", set)
		}
	})
}

// FuzzParseAppProfile reads any app's push profile, with the keys testkit.PlantKeys plants in it, and holds
// ParseAppProfile to what it promises: a refusal within strict's bounds that repeats no key, and the zero AppProfile
// with it; and a profile it takes, whose pushes from the sample template set are refused within the same bounds, or
// given. Its seeds hold the sample profile and every profile a unit table refuses.
func FuzzParseAppProfile(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(), []byte(sampleProfile))
	f.Fuzz(func(t *testing.T, data []byte) {
		profile, err := push.ParseAppProfile(testkit.PlantKeys(data), profileScope())
		testkit.CheckRefusal(t, err)
		if err != nil {
			if !reflect.DeepEqual(profile, push.AppProfile{}) {
				t.Errorf("refused a profile, giving %+v", profile)
			}
			return
		}
		set, err := push.ParseTemplateSet([]byte(sampleSet))
		if err != nil {
			t.Fatal(err)
		}
		_, err = profile.Pushes(set)
		testkit.CheckRefusal(t, err)
	})
}
