package instance_test

import (
	"os"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// parse reads doc as instance.Parse does, for the unit tests: FuzzParse's seeds hold each document it refuses.
func parse(t *testing.T, doc []byte) (instance.Instance, error) {
	t.Helper()
	got, err := instance.Parse(doc)
	if err != nil {
		testkit.CheckSeeds(t, "FuzzParse", doc)
	}
	return got, err
}

// FuzzParse reads any instance file, with the keys testkit.PlantKeys plants in it, and holds Parse to what it
// promises: a refusal within strict's bounds that repeats no key (testkit.CheckRefusal), and the zero Instance with
// it; and an instance it takes, whose hostnames are hostnames under a domain, each once, whose backup's files are
// absolute paths, each once, whose modules' data folders are absolute paths apart from one another and whose
// profiles are relative paths, and whose secrets are absolute paths. Its seeds hold the sample instance and every
// file a unit table refuses.
func FuzzParse(f *testing.F) {
	sample, err := os.ReadFile(sampleFile)
	if err != nil {
		f.Fatal(err)
	}
	testkit.CheckSeeds(f, f.Name(), sample)
	f.Fuzz(func(t *testing.T, doc []byte) {
		got, err := instance.Parse(testkit.PlantKeys(doc))
		testkit.CheckRefusal(t, err)
		if err != nil {
			if !reflect.DeepEqual(got, instance.Instance{}) {
				t.Errorf("refused an instance, giving %+v", got)
			}
			return
		}
		checkInstance(t, got)
	})
}

// checkInstance checks an instance Parse took against the format's rules for its names and paths.
func checkInstance(t *testing.T, got instance.Instance) {
	t.Helper()
	for index, hostname := range got.Hostnames {
		if !config.IsHostname(hostname) || !strings.Contains(hostname, ".") ||
			slices.Contains(got.Hostnames[:index], hostname) {
			t.Errorf("took the hostname %q", hostname)
		}
	}
	if got.Backup != nil {
		for index, file := range got.Backup.Files {
			if !config.IsAbsolutePath(file) || slices.Contains(got.Backup.Files[:index], file) {
				t.Errorf("took the backup's file %q", file)
			}
		}
	}
	for index, module := range got.Modules {
		if !config.IsAbsolutePath(module.Data) || module.Profile != "" && !config.IsRelativePath(module.Profile) {
			t.Errorf("took the module %q with the data folder %q and the profile %q", module.Module, module.Data,
				module.Profile)
		}
		for _, earlier := range got.Modules[:index] {
			if config.Overlaps(earlier.Data, module.Data) {
				t.Errorf("took the modules' data folders %q and %q, which overlap", earlier.Data, module.Data)
			}
		}
	}
	for name, path := range got.Secrets {
		if !config.IsAbsolutePath(string(path)) {
			t.Errorf("took the secret %q at %q", name, path)
		}
	}
}
