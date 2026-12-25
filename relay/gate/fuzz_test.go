package gate_test

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/gate"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// parseProfile reads data as gate.ParseProfile does, for the unit tests: FuzzParseProfile's seeds hold each profile
// it refuses.
func parseProfile(t *testing.T, data []byte, scope config.Scope) (gate.Profile, error) {
	t.Helper()
	profile, err := gate.ParseProfile(data, scope)
	if err != nil {
		testkit.CheckSeeds(t, "FuzzParseProfile", data)
	}
	return profile, err
}

// FuzzParseProfile reads any gate's profile, with the keys testkit.PlantKeys plants in it, and holds ParseProfile to
// what it promises: a refusal within strict's bounds that repeats no key (testkit.CheckRefusal), and the zero Profile
// with it. Its seeds hold the golden profiles and every profile a unit table refuses.
func FuzzParseProfile(f *testing.F) {
	for _, name := range []string{"mailbox.json", "listings.json"} {
		data, err := os.ReadFile(filepath.Join("testdata", "profiles", name))
		if err != nil {
			f.Fatal(err)
		}
		testkit.CheckSeeds(f, f.Name(), data)
	}
	f.Fuzz(func(t *testing.T, data []byte) {
		profile, err := gate.ParseProfile(testkit.PlantKeys(data), profileScope)
		testkit.CheckRefusal(t, err)
		if err != nil && !reflect.DeepEqual(profile, gate.Profile{}) {
			t.Errorf("refused a profile, giving %+v", profile)
		}
	})
}
