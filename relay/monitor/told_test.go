package monitor_test

import (
	"errors"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/monitor"
)

// openTold opens the told journal at path, and closes it as the test ends.
func openTold(t *testing.T, path string) *monitor.ToldJournal {
	t.Helper()
	told, err := monitor.OpenToldJournal(path, nil)
	if err != nil {
		t.Fatalf("OpenToldJournal: %v", err)
	}
	t.Cleanup(func() { _ = told.Close() })
	return told
}

// What a told journal keeps is what the next run of a monitor loads from the same file: the last save, whole.
func TestAToldJournalKeepsWhatWasToldForTheNextRun(t *testing.T) {
	path := filepath.Join(t.TempDir(), "told")
	first := openTold(t, path)
	if got, err := first.Load(); err != nil || len(got) != 0 {
		t.Fatalf("a new journal gives %v, %v: want nothing", got, err)
	}
	for _, told := range []map[string]monitor.State{
		{"relay.nip11": monitor.Failing, "blob.head": monitor.Failing},
		{"relay.nip11": monitor.Passing, "gate.login": monitor.Failing},
	} {
		if err := first.Save(told); err != nil {
			t.Fatalf("Save: %v", err)
		}
	}
	if err := first.Close(); err != nil {
		t.Fatal(err)
	}

	got, err := openTold(t, path).Load()
	want := map[string]monitor.State{"relay.nip11": monitor.Passing, "gate.login": monitor.Failing}
	if err != nil || !reflect.DeepEqual(got, want) {
		t.Errorf("the next run loads %v, %v: want %v, the last save alone", got, err, want)
	}
	info, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	if mode := info.Mode().Perm(); mode != 0o600 {
		t.Errorf("the journal has mode %v, want its owner's alone", mode)
	}
}

// A line that isn't what a monitor told of a canary stops a load, and the load never repeats it.
func TestAToldJournalRefusesARecordThatIsntACanarysState(t *testing.T) {
	tests := []struct {
		name, from, to string
	}{
		{"a state other than passing and failing", `"state":"failing"`, `"state":"hidden-word"`},
		{"no canary", `"canary":"blob.head"`, `"canary":""`},
		{"a key the record doesn't have", `"state":"failing"`, `"state":"failing","note":"hidden-word"`},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			path := filepath.Join(t.TempDir(), "told")
			told := openTold(t, path)
			if err := told.Save(map[string]monitor.State{"blob.head": monitor.Failing}); err != nil {
				t.Fatal(err)
			}
			_ = told.Close()
			data, err := os.ReadFile(path)
			if err != nil {
				t.Fatal(err)
			}
			if err := os.WriteFile(path, []byte(strings.Replace(string(data), test.from, test.to, 1)), 0o600); err != nil {
				t.Fatal(err)
			}
			_, err = openTold(t, path).Load()
			if !errors.Is(err, journal.ErrDamaged) || strings.Contains(err.Error(), "hidden-word") {
				t.Errorf("got %v, want journal.ErrDamaged, without the line's text", err)
			}
		})
	}
}
