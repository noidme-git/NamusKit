package monitor

import (
	"cmp"
	"fmt"
	"maps"
	"path/filepath"
	"slices"

	"github.com/noidme-git/NamusKit/relay/journal"
)

// ToldJournal is a ToldStore in a file, kept by package journal, so what a monitor told outlasts a restart and a crash:
// each Save writes the file whole beside its name, syncs it and renames it over the name, so a crash leaves the last
// save or the one before it, never a mix. The file is its owner's alone (mode 0600), and holds canaries' names and
// states, one JSON line each after the journal's header. Make one with OpenToldJournal, and Close it when the monitor
// stops.
type ToldJournal struct {
	journal *journal.Journal[toldRecord]
}

// toldRecord is what a monitor last told of one canary, as a line of its told journal.
type toldRecord struct {
	// Canary is the canary's name.
	Canary string `json:"canary"`
	// State is what the monitor last told of it: Passing or Failing.
	State State `json:"state"`
}

// OpenToldJournal opens the told journal at path, making it when there's none, in a folder that must be there
// already. log takes a line for each thing the journal recovers from, such as a last line a crash cut short, nil
// meaning none; a line names the file and a count, never a record. It fails as journal.Open does: journal.ErrName for
// a path whose last element isn't a file's name, journal.ErrHeader for a file whose header doesn't read, and the
// file system's error.
func OpenToldJournal(path string, log func(line string)) (*ToldJournal, error) {
	opened, err := journal.Open[toldRecord](journal.Options{Dir: filepath.Dir(path), Name: filepath.Base(path), Log: log})
	if err != nil {
		return nil, err
	}
	return &ToldJournal{journal: opened}, nil
}

// Load gives what the journal holds of each canary, by its name: the last record of each. It fails with
// journal.ErrDamaged for a line that isn't a record, or one that names no canary or holds a state other than Passing
// and Failing, and never repeats a line's text.
func (t *ToldJournal) Load() (map[string]State, error) {
	told := map[string]State{}
	err := t.journal.Replay(func(r toldRecord) error {
		if r.Canary == "" || r.State != Passing && r.State != Failing {
			return fmt.Errorf("monitor: a told record that isn't a canary's name and passing or failing: %w",
				journal.ErrDamaged)
		}
		told[r.Canary] = r.State
		return nil
	})
	if err != nil {
		return nil, err
	}
	return told, nil
}

// Save keeps told, a record for each canary in the order of their names, in place of all the journal held.
func (t *ToldJournal) Save(told map[string]State) error {
	return t.journal.Compact(func(yield func(toldRecord) bool) {
		for _, name := range slices.SortedFunc(maps.Keys(told), cmp.Compare) {
			if !yield(toldRecord{Canary: name, State: told[name]}) {
				return
			}
		}
	})
}

// Close closes the journal's file; a Load or Save after it fails with journal.ErrClosed.
func (t *ToldJournal) Close() error {
	return t.journal.Close()
}
