package backup_test

import (
	"context"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/backup"
	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/journal"
)

// record is a record of a test's journal.
type record struct {
	N int `json:"n"`
}

// ban is a ban list's entry of an event, by an ID made from n.
func ban(n int) bans.Entry {
	return bans.Entry{Subject: bans.Event, Value: fmt.Sprintf("%064x", n), Why: "test.removed", Ticket: "T-1",
		At: madeAt.Add(-time.Hour)}
}

func TestStateFilesAreCopiedAsTheirProgramsReopenThem(t *testing.T) {
	state := t.TempDir()
	// A journal of three records, a fourth being written as Make copies it: its line isn't whole yet.
	j, err := journal.Open[record](journal.Options{Dir: state, Name: "holds"})
	if err != nil {
		t.Fatal(err)
	}
	for n := 1; n <= 3; n++ {
		if err := j.Append(record{n}); err != nil {
			t.Fatal(err)
		}
	}
	generation := j.Generation()
	if err := j.Close(); err != nil {
		t.Fatal(err)
	}
	holds := filepath.Join(state, "holds")
	if err := appendTo(holds, `{"n":4`); err != nil {
		t.Fatal(err)
	}
	// A ban list of two entries; a moderator's tool appends a third while the export runs.
	bansPath := filepath.Join(state, "bans")
	if err := os.WriteFile(bansPath, nil, 0o600); err != nil {
		t.Fatal(err)
	}
	if err := banfile.NewWriter(bansPath, nil).Append(ban(1), ban(2)); err != nil {
		t.Fatal(err)
	}
	written, err := os.ReadFile(bansPath)
	if err != nil {
		t.Fatal(err)
	}
	third, err := bans.Parse(written).Append(ban(3))
	if err != nil {
		t.Fatal(err)
	}

	fake := newFake(t, event(30402, 1, `[["d","y"]]`))
	t.Setenv(fakeDuring, bansPath)
	t.Setenv(fakeDuringLine, string(third))
	public, private := keyPair(t)
	target := &memoryTarget{}
	made, err := backup.Make(context.Background(), backup.Options{
		Events: backup.Strfry{Binary: fake.binary}, Kinds: []int{30402}, Files: []string{bansPath, holds},
		Key: public, Target: target, Work: t.TempDir(), Now: func() time.Time { return madeAt },
	})
	if err != nil {
		t.Fatal(err)
	}
	names, files := opened(t, target, private, made.Name)
	wantNames := []string{"events.jsonl", "files" + bansPath, "files" + holds}
	if !slices.Equal(names, wantNames) {
		t.Fatalf("the archive holds %q, want %q", names, wantNames)
	}

	// The journal's copy opens as the journal would after a crash: its three records, its fourth dropped.
	copied := t.TempDir()
	if err := os.WriteFile(filepath.Join(copied, "holds"), []byte(files["files"+holds]), 0o600); err != nil {
		t.Fatal(err)
	}
	var logged []string
	reopened, err := journal.Open[record](journal.Options{Dir: copied, Name: "holds",
		Log: func(line string) { logged = append(logged, line) }})
	if err != nil {
		t.Fatal(err)
	}
	defer reopened.Close()
	var replayed []int
	if err := reopened.Replay(func(r record) error { replayed = append(replayed, r.N); return nil }); err != nil {
		t.Fatal(err)
	}
	if !slices.Equal(replayed, []int{1, 2, 3}) || reopened.Generation() != generation || len(logged) != 1 {
		t.Errorf("the journal's copy replayed %v, generation kept %v, logged %q; want 1 to 3, kept, the torn line",
			replayed, reopened.Generation() == generation, logged)
	}

	// The ban list's copy holds the entry appended during the export.
	list := bans.Parse([]byte(files["files"+bansPath]))
	var banned []string
	for _, e := range list.Entries() {
		banned = append(banned, e.Value)
	}
	if want := []string{ban(1).Value, ban(2).Value, ban(3).Value}; !slices.Equal(banned, want) ||
		len(list.Problems()) != 0 {
		t.Errorf("the ban list's copy holds %d entries with problems %v, want the three, the last made during "+
			"the export", len(banned), list.Problems())
	}
}

func TestMakeRefusesStateFilesItCantCopy(t *testing.T) {
	state := t.TempDir()
	plain := filepath.Join(state, "bans")
	if err := os.WriteFile(plain, nil, 0o600); err != nil {
		t.Fatal(err)
	}
	pipe := filepath.Join(state, "pipe")
	if err := syscall.Mkfifo(pipe, 0o600); err != nil {
		t.Fatal(err)
	}
	for _, test := range []struct {
		name  string
		files []string
		want  error
	}{
		{"a relative path", []string{"bans"}, backup.ErrOptions},
		{"a path not clean", []string{state + "/./bans"}, backup.ErrOptions},
		{"a path given twice", []string{plain, plain}, backup.ErrOptions},
		{"a file that isn't there", []string{filepath.Join(state, "gone")}, fs.ErrNotExist},
		{"a folder", []string{state}, backup.ErrState},
		{"a pipe", []string{pipe}, backup.ErrState},
	} {
		t.Run(test.name, func(t *testing.T) {
			fake := newFake(t)
			public, _ := keyPair(t)
			target, work := &memoryTarget{}, t.TempDir()
			_, err := backup.Make(context.Background(), backup.Options{
				Events: backup.Strfry{Binary: fake.binary}, Files: test.files, Key: public, Target: target,
				Work: work, Now: func() time.Time { return madeAt },
			})
			if !errors.Is(err, test.want) {
				t.Errorf("Make: %v, want %v", err, test.want)
			}
			if len(target.backups) != 0 {
				t.Errorf("a backup went to the target without every state file")
			}
			if err != nil && strings.Contains(err.Error(), "plinth") {
				t.Errorf("the error quotes a file's contents")
			}
		})
	}
}
