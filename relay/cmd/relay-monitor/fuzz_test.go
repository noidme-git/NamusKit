package main

import (
	"bytes"
	"encoding/hex"
	"encoding/json"
	"os"
	"path/filepath"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
)

// writePush writes text as the -push file at path, as a test's setup does, and checks that FuzzReadPush's seeds hold
// it.
func writePush(t *testing.T, path, text string) {
	t.Helper()
	writeFile(t, path, text, 0o644)
	testkit.CheckSeeds(t, "FuzzReadPush", []byte(text))
}

// FuzzReadPush reads any file, with the keys testkit.PlantKeys plants in it, as the -push file, and holds readPush to
// what it promises: a refusal within strict's bounds that repeats no key (testkit.CheckRefusal), and no apps with it;
// and apps it takes, each the one the file names, as encoding/json reads it: its key's ID, its key, from its 64 hex
// digits, and its labels. Its seeds hold every push file a unit test writes.
func FuzzReadPush(f *testing.F) {
	path := filepath.Join(f.TempDir(), "push.json")
	testkit.CheckSeeds(f, f.Name(), []byte(`{"v":1,"apps":{}}`))
	f.Fuzz(func(t *testing.T, file []byte) {
		file = testkit.PlantKeys(file)
		if err := os.WriteFile(path, file, 0o644); err != nil {
			t.Fatal(err)
		}
		apps, err := readPush(path)
		testkit.CheckRefusal(t, err)
		if err != nil {
			if apps != nil {
				t.Errorf("refused the file, giving %v", apps)
			}
			return
		}
		var read struct {
			Apps map[string]struct {
				KeyID   uint8  `json:"keyID"`
				Key     string `json:"key"`
				Request string `json:"request"`
				Answer  string `json:"answer"`
			} `json:"apps"`
		}
		if err := json.Unmarshal(file, &read); err != nil || len(read.Apps) != len(apps) {
			t.Fatalf("took %d apps from a file encoding/json reads as %d, %v", len(apps), len(read.Apps), err)
		}
		for name, app := range read.Apps {
			took, isTaken := apps[name]
			key, err := hex.DecodeString(app.Key)
			if !isTaken || err != nil || took.Key.ID != app.KeyID || !bytes.Equal(took.Key.Key[:], key) ||
				string(took.Labels.Request) != app.Request || string(took.Labels.Answer) != app.Answer {
				t.Errorf("took the app %q as %+v, which the file gives as %+v", name, took, app)
			}
		}
	})
}
