package main

import (
	"path/filepath"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
)

// FuzzReadConfig reads any file as the command's configuration, and holds readConfig to what every loader promises
// (testkit.CheckLoad), and a configuration it takes to this command's rules: its version, an ssh program named by its
// absolute path, never looked for on a PATH, and key files, the member's always and the evidence key's when it names
// one, at absolute paths, so no file is opened by the folder the command happens to run in. Its seeds hold every
// configuration a unit table reads.
func FuzzReadConfig(f *testing.F) {
	path := filepath.Join(f.TempDir(), "modctl.json")
	testkit.CheckSeeds(f, f.Name(), []byte(testConfig))
	f.Fuzz(func(t *testing.T, given []byte) {
		c, isTaken := testkit.CheckLoad(t, path, given, readConfig)
		if isTaken && (c.V != 1 || len(c.SSH) == 0 || !filepath.IsAbs(c.SSH[0]) || !filepath.IsAbs(c.Key) ||
			c.Evidence != "" && !filepath.IsAbs(c.Evidence)) {
			t.Errorf("took the configuration %+v", c)
		}
	})
}
