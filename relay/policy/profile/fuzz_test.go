package profile_test

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
)

// FuzzBuild loads any profile, with the keys testkit.PlantKeys plants in it, beside a list file, and builds it with
// the unit tests' faulty registry and one secret, as build does, and holds Load and Build to what they promise: a
// refusal within strict's bounds that repeats no key (testkit.CheckRefusal), and no chain with it, nor without one.
// Its seeds hold the golden profiles and every profile a unit table refuses.
func FuzzBuild(f *testing.F) {
	golden, err := filepath.Glob(filepath.Join("testdata", "golden", "*.json"))
	if err != nil || len(golden) == 0 {
		f.Fatalf("the golden profiles: %v", err)
	}
	for _, file := range golden {
		data, err := os.ReadFile(file)
		if err != nil {
			f.Fatal(err)
		}
		testkit.CheckSeeds(f, f.Name(), data)
	}
	f.Fuzz(func(t *testing.T, text []byte) {
		built, err := loadAndBuild(testkit.PlantKeys(text))
		testkit.CheckRefusal(t, err)
		if (err == nil) != (built != nil) {
			t.Errorf("built %v, refused %v", built, err)
		}
	})
}
