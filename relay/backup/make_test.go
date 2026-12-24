package backup_test

import (
	"archive/tar"
	"bytes"
	"context"
	"errors"
	"io"
	"os"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/backup"
	"github.com/noidme-git/NamusKit/relay/keyfile"
)

// memoryTarget keeps backups in memory, for the tests: a Target that's no folder and no storage.
type memoryTarget struct {
	lock    sync.Mutex
	backups map[string][]byte
}

func (m *memoryTarget) Put(_ context.Context, name string, backup io.ReadSeeker) error {
	data, err := io.ReadAll(backup)
	if err != nil {
		return err
	}
	m.lock.Lock()
	defer m.lock.Unlock()
	if m.backups == nil {
		m.backups = map[string][]byte{}
	}
	m.backups[name] = data
	return nil
}

// madeAt is the time the tests' backups are made at.
var madeAt = time.Date(2026, 12, 24, 2, 0, 0, 0, time.UTC)

// opened opens the backup the target keeps under name with the backup key's private half, and gives its archive's
// files by their names, in the archive's order.
func opened(t *testing.T, target *memoryTarget, private keyfile.Key, name string) ([]string, map[string]string) {
	t.Helper()
	sealed, found := target.backups[name]
	if !found {
		t.Fatalf("no backup named %s at the target", name)
	}
	var plain bytes.Buffer
	if err := backup.Open(private, name, bytes.NewReader(sealed), &plain); err != nil {
		t.Fatal(err)
	}
	reader := tar.NewReader(&plain)
	var names []string
	files := map[string]string{}
	for {
		header, err := reader.Next()
		if err == io.EOF {
			return names, files
		}
		if err != nil {
			t.Fatal(err)
		}
		data, err := io.ReadAll(reader)
		if err != nil {
			t.Fatal(err)
		}
		names = append(names, header.Name)
		files[header.Name] = string(data)
	}
}

// lines are the events, each a line, as a file of them holds them.
func lines(events ...string) string {
	var text string
	for _, e := range events {
		text += e + "\n"
	}
	return text
}

func TestEveryBackupKeepsDeletionsAndOnlyTheKindsAskedFor(t *testing.T) {
	profile, note, deletion := event(0, 1, ""), event(1, 2, ""), event(5, 3, `[["a","30402:x:y"],["k","30402"]]`)
	wrap, label, listing := event(1059, 4, ""), event(1985, 5, ""), event(30402, 6, `[["d","y"]]`)
	all := []string{profile, note, deletion, wrap, label, listing}
	for _, test := range []struct {
		name    string
		kinds   []int
		filter  string
		kept    []string
		leftOut int
	}{
		{"listings alone", []int{30402}, `{"kinds":[5,30402]}`, []string{deletion, listing}, 4},
		{"the durable kinds", []int{30402, 0, 1985}, `{"kinds":[0,5,1985,30402]}`,
			[]string{profile, deletion, label, listing}, 2},
		{"deletions named too", []int{5, 30402, 30402}, `{"kinds":[5,30402]}`, []string{deletion, listing}, 4},
		{"none named", nil, `{"kinds":[5]}`, []string{deletion}, 5},
	} {
		t.Run(test.name, func(t *testing.T) {
			fake := newFake(t, all...)
			public, private := keyPair(t)
			target := &memoryTarget{}
			var logged []string
			made, err := backup.Make(context.Background(), backup.Options{
				Events: backup.Strfry{Binary: fake.binary, Config: "/etc/strfry.conf"},
				Kinds:  test.kinds,
				Key:    public,
				Target: target,
				Work:   t.TempDir(),
				Now:    func() time.Time { return madeAt },
				Log:    func(line string) { logged = append(logged, line) },
			})
			if err != nil {
				t.Fatal(err)
			}
			want := backup.Made{Name: "20261224T020000Z.backup", Events: len(test.kept), LeftOut: test.leftOut,
				Size: int64(len(target.backups["20261224T020000Z.backup"]))}
			if made != want {
				t.Errorf("made %+v, want %+v", made, want)
			}
			calls := fake.calls(t)
			wantCall := []string{"--config=/etc/strfry.conf", "scan", test.filter}
			if len(calls) != 1 || !slices.Equal(calls[0], wantCall) {
				t.Errorf("strfry was run with %q, want once with %q", calls, wantCall)
			}
			names, files := opened(t, target, private, made.Name)
			if !slices.Equal(names, []string{"events.jsonl"}) {
				t.Errorf("the archive holds %q, want the events alone", names)
			}
			if files["events.jsonl"] != lines(test.kept...) {
				t.Errorf("the backup's events are\n%s\nwant\n%s", files["events.jsonl"], lines(test.kept...))
			}
			for _, line := range logged {
				if strings.Contains(line, "plinth") || strings.Contains(line, "0000000000000000") {
					t.Errorf("a log line holds an event's contents or IDs: %q", line)
				}
			}
		})
	}
}

func TestAFailedExportMakesNoBackup(t *testing.T) {
	for _, test := range []struct {
		name   string
		events []string
		exit   string
		want   error
	}{
		{"strfry fails", []string{event(5, 1, "")}, "1", backup.ErrExport},
		{"a line that isn't an event", []string{event(5, 1, ""), `{"kind":5}`}, "", backup.ErrExport},
	} {
		t.Run(test.name, func(t *testing.T) {
			fake := newFake(t, test.events...)
			if test.exit != "" {
				t.Setenv(fakeExit, test.exit)
			}
			public, _ := keyPair(t)
			target, work := &memoryTarget{}, t.TempDir()
			_, err := backup.Make(context.Background(), backup.Options{
				Events: backup.Strfry{Binary: fake.binary}, Kinds: []int{30402}, Key: public, Target: target,
				Work: work, Now: func() time.Time { return madeAt },
			})
			if !errors.Is(err, test.want) {
				t.Errorf("Make: %v, want %v", err, test.want)
			}
			if len(target.backups) != 0 {
				t.Errorf("a backup went to the target after a failed export")
			}
			if left, _ := os.ReadDir(work); len(left) != 0 {
				t.Errorf("Make left %d files in its work folder", len(left))
			}
		})
	}
}

func TestMakeRefusesWhatItCantBackUp(t *testing.T) {
	fake := newFake(t)
	public, _ := keyPair(t)
	good := backup.Options{Events: backup.Strfry{Binary: fake.binary}, Key: public, Target: &memoryTarget{},
		Work: t.TempDir(), Now: func() time.Time { return madeAt }}
	for _, test := range []struct {
		name   string
		change func(*backup.Options)
		want   error
	}{
		{"a kind out of range", func(o *backup.Options) { o.Kinds = []int{65536} }, backup.ErrOptions},
		{"gift wraps", func(o *backup.Options) { o.Kinds = []int{30402, 1059} }, backup.ErrOptions},
		{"a program not named by its full path", func(o *backup.Options) { o.Events.Binary = "strfry" },
			backup.ErrOptions},
		{"no public key", func(o *backup.Options) { o.Key = keyfile.Key{} }, backup.ErrKey},
		{"no target", func(o *backup.Options) { o.Target = nil }, backup.ErrOptions},
	} {
		o := good
		test.change(&o)
		if _, err := backup.Make(context.Background(), o); !errors.Is(err, test.want) {
			t.Errorf("%s: %v, want %v", test.name, err, test.want)
		}
	}
	if calls := fake.calls(t); len(calls) != 0 {
		t.Errorf("strfry ran %d times for options Make refuses", len(calls))
	}
}
