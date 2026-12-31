package main

import (
	"os"
	"path"
	"path/filepath"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/instance"
)

// TestTheSampleBacksUpTheCaseJournal: the kit's sample instance backs the case journal up from where the worker keeps
// it, in its moderation module's data folder.
func TestTheSampleBacksUpTheCaseJournal(t *testing.T) {
	data, err := os.ReadFile(filepath.FromSlash("../../templates/instance/sample.json"))
	if err != nil {
		t.Fatal(err)
	}
	in, err := instance.Parse(data)
	if err != nil {
		t.Fatalf("instance.Parse: %v", err)
	}
	module := slices.IndexFunc(in.Modules, func(m instance.Module) bool { return m.Module == instance.Moderation })
	if module < 0 {
		t.Fatal("the sample runs no moderation worker")
	}
	if journal := path.Join(in.Modules[module].Data, casesFolder, casesFile); !slices.Contains(in.Backup.Files, journal) {
		t.Errorf("the sample's backup copies %q, want the case journal, %s, among them", in.Backup.Files, journal)
	}
}
