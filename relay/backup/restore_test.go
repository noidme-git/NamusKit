package backup_test

import (
	"archive/tar"
	"bytes"
	"context"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/backup"
	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// addressOf is the address of an addressable event's line, as package nostr writes it.
func addressOf(t *testing.T, line string) string {
	t.Helper()
	e, err := nostr.ParseEvent([]byte(line))
	if err != nil {
		t.Fatal(err)
	}
	address, addressable := e.Address()
	if !addressable {
		t.Fatal("not an addressable event")
	}
	return address.String()
}

// authorOf is the author of an event's line.
func authorOf(t *testing.T, line string) string {
	t.Helper()
	e, err := nostr.ParseEvent([]byte(line))
	if err != nil {
		t.Fatal(err)
	}
	return e.PubKey
}

// archiveFile opens the backup the target keeps under name into a file, as the open step does, and opens that file
// for a restore.
func archiveFile(t *testing.T, folder string, private keyfile.Key, name string) *os.File {
	t.Helper()
	sealed, err := os.Open(filepath.Join(folder, name))
	if err != nil {
		t.Fatal(err)
	}
	defer sealed.Close()
	plain, err := os.Create(filepath.Join(t.TempDir(), "archive.tar"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { plain.Close() })
	if err := backup.Open(private, name, sealed, plain); err != nil {
		t.Fatal(err)
	}
	return plain
}

func TestARestoreBringsBackNoRemovedListing(t *testing.T) {
	kept := event(30402, 1, `[["d","bench"]]`)
	takenDown := event(30402, 2, `[["d","lamp"]]`)
	rejected := event(30402, 3, `[["d","kettle"]]`)
	vanishedOld := event(30402, 4, `[["d","rug"]]`)
	deletion := event(5, 5, `[["a","30402:x:y"],["k","30402"]]`)
	removedLater := event(30402, 6, `[["d","desk"]]`)
	profile := event(0, 7, "")

	for _, test := range []struct {
		name string
		// later bans an event after the backup, in a ban list that isn't the backup's.
		later    bool
		imported []string
		leftOut  int
	}{
		{"with the backup's ban list", false, []string{kept, deletion, removedLater, profile}, 3},
		{"with a newer ban list", true, []string{kept, deletion, profile}, 4},
	} {
		t.Run(test.name, func(t *testing.T) {
			state := t.TempDir()
			bansPath := filepath.Join(state, "bans")
			if err := os.WriteFile(bansPath, nil, 0o600); err != nil {
				t.Fatal(err)
			}
			// A takedown bans the listing's address; a rejection bans the event; a key that vanished bans its
			// events dated before it did.
			writer := banfile.NewWriter(bansPath, nil)
			if err := writer.Append(
				bans.Entry{Subject: bans.Address, Value: addressOf(t, takenDown), Why: "takedown", Ticket: "T-1",
					At: madeAt.Add(-48 * time.Hour)},
				bans.Entry{Subject: bans.Event, Value: fmt.Sprintf("%064x", 3), Why: "rejected", Ticket: "T-2",
					At: madeAt.Add(-48 * time.Hour)},
				bans.Entry{Subject: bans.Vanished, Value: authorOf(t, vanishedOld), Why: "vanished", Ticket: "T-3",
					At: time.Unix(1_766_000_100, 0)},
			); err != nil {
				t.Fatal(err)
			}
			holds := filepath.Join(state, "holds")
			if err := os.WriteFile(holds, []byte(`{"v":1}`+"\n"+`{"held":1}`+"\n"), 0o600); err != nil {
				t.Fatal(err)
			}
			fake := newFake(t, kept, takenDown, rejected, vanishedOld, deletion, removedLater, profile)
			public, private := keyPair(t)
			folder := t.TempDir()
			made, err := backup.Make(context.Background(), backup.Options{
				Events: backup.Strfry{Binary: fake.binary, Config: "/etc/strfry.conf"}, Kinds: []int{0, 30402},
				Files: []string{bansPath, holds}, Key: public, Target: backup.Folder{Path: folder}, Work: t.TempDir(),
				Now: func() time.Time { return madeAt },
			})
			if err != nil {
				t.Fatal(err)
			}
			backedUp := map[string][]byte{}
			for _, path := range []string{bansPath, holds} {
				if backedUp[path], err = os.ReadFile(path); err != nil {
					t.Fatal(err)
				}
			}

			// The machine is lost: its state goes, and only the backup is left.
			for _, path := range []string{bansPath, holds} {
				if err := os.Remove(path); err != nil {
					t.Fatal(err)
				}
			}
			ban := bansPath
			if test.later {
				ban = filepath.Join(t.TempDir(), "bans")
				newer := append(bytes.Clone(backedUp[bansPath]), mustAppend(t, backedUp[bansPath], bans.Entry{
					Subject: bans.Address, Value: addressOf(t, removedLater), Why: "takedown", Ticket: "T-4",
					At: madeAt.Add(time.Hour)})...)
				if err := os.WriteFile(ban, newer, 0o600); err != nil {
					t.Fatal(err)
				}
			}
			restored, err := backup.Restore(context.Background(), backup.RestoreOptions{
				Archive: archiveFile(t, folder, private, made.Name),
				Events:  backup.Strfry{Binary: fake.binary, Config: "/etc/strfry.conf"},
				Files:   []string{bansPath, holds},
				Bans:    ban,
				Now:     func() time.Time { return madeAt.Add(2 * time.Hour) },
			})
			if err != nil {
				t.Fatal(err)
			}
			if want := (backup.Restored{Events: len(test.imported), LeftOut: test.leftOut, Files: 2}); restored != want {
				t.Errorf("restored %+v, want %+v", restored, want)
			}
			imported, err := os.ReadFile(fake.imported)
			if err != nil {
				t.Fatal(err)
			}
			if string(imported) != lines(test.imported...) {
				t.Errorf("imported\n%s\nwant\n%s", imported, lines(test.imported...))
			}
			calls := fake.calls(t)
			if last := calls[len(calls)-1]; fmt.Sprint(last) != "[--config=/etc/strfry.conf import]" {
				t.Errorf("strfry's import ran as %q", last)
			}
			for path, want := range backedUp {
				got, err := os.ReadFile(path)
				if err != nil {
					t.Fatal(err)
				}
				info, err := os.Stat(path)
				if err != nil {
					t.Fatal(err)
				}
				if !bytes.Equal(got, want) || info.Mode().Perm() != 0o600 {
					t.Errorf("%s came back as %d bytes, mode %04o; want the backup's %d, mode 0600",
						filepath.Base(path), len(got), info.Mode().Perm(), len(want))
				}
			}
		})
	}
}

// mustAppend is the line that appends e to the ban list file holds.
func mustAppend(t *testing.T, holds []byte, e bans.Entry) []byte {
	t.Helper()
	line, err := bans.Parse(holds).Append(e)
	if err != nil {
		t.Fatal(err)
	}
	return line
}

// handMadeArchive is an archive made by hand, as someone who has the backup key's public half could seal one.
type handMadeArchive struct {
	name     string
	typeflag byte
	body     string
}

// tarOf writes entries as a tar into a file, and opens it for a restore.
func tarOf(t *testing.T, entries ...handMadeArchive) *os.File {
	t.Helper()
	var data bytes.Buffer
	writer := tar.NewWriter(&data)
	for _, e := range entries {
		header := &tar.Header{Name: e.name, Typeflag: e.typeflag, Mode: 0o600, Size: int64(len(e.body))}
		if e.typeflag == tar.TypeSymlink {
			header.Size, header.Linkname = 0, "/etc/hosts"
		}
		if err := writer.WriteHeader(header); err != nil {
			t.Fatal(err)
		}
		if e.typeflag == tar.TypeReg {
			if _, err := writer.Write([]byte(e.body)); err != nil {
				t.Fatal(err)
			}
		}
	}
	if err := writer.Close(); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(t.TempDir(), "archive.tar")
	if err := os.WriteFile(path, data.Bytes(), 0o600); err != nil {
		t.Fatal(err)
	}
	file, err := os.Open(path)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { file.Close() })
	return file
}

func TestARestoreTakesNothingOnTrustFromAnArchive(t *testing.T) {
	state := t.TempDir()
	listed, unlisted := filepath.Join(state, "bans"), filepath.Join(state, "other")
	if err := os.WriteFile(listed, nil, 0o600); err != nil {
		t.Fatal(err)
	}
	events := handMadeArchive{"events.jsonl", tar.TypeReg, lines(event(30402, 1, `[["d","bench"]]`))}
	bansEntry := handMadeArchive{"files" + listed, tar.TypeReg, ""}
	for _, test := range []struct {
		name    string
		entries []handMadeArchive
	}{
		{"a file the operator doesn't list", []handMadeArchive{events, {"files" + unlisted, tar.TypeReg, "x\n"}}},
		{"a path out of its folder", []handMadeArchive{events, {"files" + state + "/../other", tar.TypeReg, "x\n"}}},
		{"a link", []handMadeArchive{events, {"files" + listed, tar.TypeSymlink, ""}}},
		{"a file given twice", []handMadeArchive{events, bansEntry, bansEntry}},
		{"no events", []handMadeArchive{bansEntry}},
		{"events given twice", []handMadeArchive{events, events}},
		{"a line that isn't an event", []handMadeArchive{{"events.jsonl", tar.TypeReg, "plinth\n"}}},
		{"an entry of another name", []handMadeArchive{events, {"notes.txt", tar.TypeReg, "x\n"}}},
	} {
		t.Run(test.name, func(t *testing.T) {
			fake := newFake(t)
			_, err := backup.Restore(context.Background(), backup.RestoreOptions{
				Archive: tarOf(t, test.entries...), Events: backup.Strfry{Binary: fake.binary},
				Files: []string{listed}, Bans: listed, Now: func() time.Time { return madeAt },
			})
			if !errors.Is(err, backup.ErrArchive) {
				t.Errorf("Restore: %v, want ErrArchive", err)
			}
			if _, err := os.Stat(unlisted); !errors.Is(err, fs.ErrNotExist) {
				t.Errorf("a file the operator doesn't list was written")
			}
			if calls := fake.calls(t); len(calls) != 0 {
				t.Errorf("strfry ran for an archive a restore refuses")
			}
		})
	}
}

func TestARestoreStopsWhenTheImportFailsOrTheBanListIsMissing(t *testing.T) {
	state := t.TempDir()
	listed := filepath.Join(state, "bans")
	archive := []handMadeArchive{{"events.jsonl", tar.TypeReg, lines(event(30402, 1, `[["d","bench"]]`))},
		{"files" + listed, tar.TypeReg, ""}}

	fake := newFake(t)
	t.Setenv(fakeExit, "1")
	_, err := backup.Restore(context.Background(), backup.RestoreOptions{
		Archive: tarOf(t, archive...), Events: backup.Strfry{Binary: fake.binary}, Files: []string{listed},
		Bans: listed, Now: func() time.Time { return madeAt },
	})
	if !errors.Is(err, backup.ErrImport) {
		t.Errorf("a failed import: %v, want ErrImport", err)
	}

	t.Setenv(fakeExit, "")
	if err := os.Remove(listed); err != nil { // the failed import's restore put it back
		t.Fatal(err)
	}
	missing := filepath.Join(t.TempDir(), "bans")
	fake = newFake(t)
	_, err = backup.Restore(context.Background(), backup.RestoreOptions{
		Archive: tarOf(t, archive...), Events: backup.Strfry{Binary: fake.binary}, Files: []string{listed},
		Bans: missing, Now: func() time.Time { return madeAt },
	})
	if !errors.Is(err, fs.ErrNotExist) {
		t.Errorf("no ban list: %v, want the error that it isn't there", err)
	}
	if _, err := os.Lstat(listed); !errors.Is(err, fs.ErrNotExist) {
		t.Errorf("a state file was put back for a restore with no ban list")
	}
	if calls := fake.calls(t); len(calls) != 0 {
		t.Errorf("strfry imported events with no ban list to leave out what it bans")
	}
}

func TestARestoreLeavesAStateFileThatsThereAndDiffersAlone(t *testing.T) {
	listing := event(30402, 1, `[["d","bench"]]`)
	for _, test := range []struct {
		name string
		// there puts what's at the ban list's path when the restore runs, or nothing.
		there func(t *testing.T, path string)
		// refused says whether the restore refuses, leaving what's there alone.
		refused bool
	}{
		{"a newer ban list", func(t *testing.T, path string) {
			if err := os.WriteFile(path, nil, 0o600); err != nil {
				t.Fatal(err)
			}
			if err := banfile.NewWriter(path, nil).Append(bans.Entry{Subject: bans.Event,
				Value: fmt.Sprintf("%064x", 1), Why: "takedown", Ticket: "T-1", At: madeAt.Add(time.Hour)}); err != nil {
				t.Fatal(err)
			}
		}, true},
		{"a folder", func(t *testing.T, path string) {
			if err := os.Mkdir(path, 0o700); err != nil {
				t.Fatal(err)
			}
		}, true},
		{"a link to the backup's copy", func(t *testing.T, path string) {
			copied := filepath.Join(t.TempDir(), "bans")
			if err := os.WriteFile(copied, nil, 0o600); err != nil {
				t.Fatal(err)
			}
			if err := os.Symlink(copied, path); err != nil {
				t.Fatal(err)
			}
		}, true},
		{"the backup's own copy, as a restore that failed left it", func(t *testing.T, path string) {
			if err := os.WriteFile(path, nil, 0o600); err != nil {
				t.Fatal(err)
			}
		}, false},
		{"nothing, as on a new machine", func(*testing.T, string) {}, false},
	} {
		t.Run(test.name, func(t *testing.T) {
			state := t.TempDir()
			bansPath := filepath.Join(state, "bans")
			test.there(t, bansPath)
			before, _ := os.Lstat(bansPath)
			entriesBefore := names(t, state)
			var beforeBytes []byte
			if before != nil && before.Mode().IsRegular() {
				beforeBytes, _ = os.ReadFile(bansPath)
			}
			fake := newFake(t)
			restored, err := backup.Restore(context.Background(), backup.RestoreOptions{
				Archive: tarOf(t, handMadeArchive{"events.jsonl", tar.TypeReg, lines(listing)},
					handMadeArchive{"files" + bansPath, tar.TypeReg, ""}),
				Events: backup.Strfry{Binary: fake.binary}, Files: []string{bansPath}, Bans: bansPath,
				Now: func() time.Time { return madeAt.Add(2 * time.Hour) },
			})
			if !test.refused {
				if err != nil {
					t.Fatalf("Restore: %v", err)
				}
				if want := (backup.Restored{Events: 1, Files: 1}); restored != want {
					t.Errorf("restored %+v, want %+v", restored, want)
				}
				return
			}
			if !errors.Is(err, fs.ErrExist) || !strings.Contains(fmt.Sprint(err), bansPath) {
				t.Fatalf("Restore: %v, want an error fs.ErrExist matches, naming %s", err, bansPath)
			}
			after, _ := os.Lstat(bansPath)
			if after == nil || after.Mode() != before.Mode() || !os.SameFile(before, after) {
				t.Errorf("what was at the state file's path was replaced")
			}
			if beforeBytes != nil {
				if afterBytes, _ := os.ReadFile(bansPath); !bytes.Equal(afterBytes, beforeBytes) {
					t.Errorf("the newer ban list was changed")
				}
			}
			if after := names(t, state); !slices.Equal(after, entriesBefore) {
				t.Errorf("the state folder holds %q, want what it held, %q", after, entriesBefore)
			}
			if calls := fake.calls(t); len(calls) != 0 {
				t.Errorf("strfry ran for a restore that was refused")
			}
		})
	}
}

func TestADryRunChecksAndCountsAndWritesNothing(t *testing.T) {
	kept, takenDown := event(30402, 1, `[["d","bench"]]`), event(30402, 2, `[["d","lamp"]]`)
	backedUpBans := filepath.Join(t.TempDir(), "bans")
	if err := os.WriteFile(backedUpBans, nil, 0o600); err != nil {
		t.Fatal(err)
	}
	if err := banfile.NewWriter(backedUpBans, nil).Append(bans.Entry{Subject: bans.Event,
		Value: fmt.Sprintf("%064x", 2), Why: "takedown", Ticket: "T-1", At: madeAt.Add(-time.Hour)}); err != nil {
		t.Fatal(err)
	}
	banList, err := os.ReadFile(backedUpBans)
	if err != nil {
		t.Fatal(err)
	}
	// The machine is new: the ban list isn't at its path, and the backup's copy is the one the import is checked
	// against.
	bansPath := filepath.Join(t.TempDir(), "bans")
	fake := newFake(t)
	var logged []string
	restored, err := backup.Restore(context.Background(), backup.RestoreOptions{
		Archive: tarOf(t, handMadeArchive{"events.jsonl", tar.TypeReg, lines(kept, takenDown)},
			handMadeArchive{"files" + bansPath, tar.TypeReg, string(banList)}),
		Events: backup.Strfry{Binary: fake.binary}, Files: []string{bansPath}, Bans: bansPath,
		Now: func() time.Time { return madeAt }, Log: func(line string) { logged = append(logged, line) },
		DryRun: true,
	})
	if err != nil {
		t.Fatalf("a dry run: %v", err)
	}
	if want := (backup.Restored{Events: 1, LeftOut: 1, Files: 1}); restored != want {
		t.Errorf("a dry run counted %+v, want %+v", restored, want)
	}
	if _, err := os.Lstat(bansPath); !errors.Is(err, fs.ErrNotExist) {
		t.Errorf("a dry run put a state file back")
	}
	if calls := fake.calls(t); len(calls) != 0 {
		t.Errorf("a dry run ran strfry: %q", calls)
	}
	if len(logged) != 1 || !strings.Contains(logged[0], "dry run") || strings.Contains(logged[0], "plinth") {
		t.Errorf("a dry run logged %q, want one line that says it's a dry run, with no event in it", logged)
	}
}

func TestTheRefusalOfTheBanListSaysToGiveItsNewPathAsTheBanList(t *testing.T) {
	listing := event(30402, 1, `[["d","bench"]]`)
	for _, test := range []struct {
		name string
		// differing is the state file that's there and differs from the backup's copy.
		differing string
		// banList says whether the refusal says to give the file's new path as the ban list: a restore run again
		// with the same ban list, once the file is moved aside, checks the import against the backup's copy.
		banList bool
	}{
		{"the ban list", "bans", true},
		{"another state file", "holds", false},
	} {
		t.Run(test.name, func(t *testing.T) {
			state := t.TempDir()
			bansPath, holds := filepath.Join(state, "bans"), filepath.Join(state, "holds")
			there := filepath.Join(state, test.differing)
			if err := os.WriteFile(there, []byte("written since the backup\n"), 0o600); err != nil {
				t.Fatal(err)
			}
			fake := newFake(t)
			_, err := backup.Restore(context.Background(), backup.RestoreOptions{
				Archive: tarOf(t, handMadeArchive{"events.jsonl", tar.TypeReg, lines(listing)},
					handMadeArchive{"files" + bansPath, tar.TypeReg, ""},
					handMadeArchive{"files" + holds, tar.TypeReg, ""}),
				Events: backup.Strfry{Binary: fake.binary}, Files: []string{bansPath, holds}, Bans: bansPath,
				Now: func() time.Time { return madeAt },
			})
			if !errors.Is(err, fs.ErrExist) || !strings.Contains(fmt.Sprint(err), there) {
				t.Fatalf("Restore: %v, want an error fs.ErrExist matches, naming %s", err, there)
			}
			if says := strings.Contains(err.Error(), "give its new path as the ban list"); says != test.banList {
				t.Errorf("the refusal %q says to give the file's new path as the ban list: %v, want %v", err, says,
					test.banList)
			}
		})
	}
}

func TestTheRestoreLogsWhichBanListTheImportWasCheckedAgainst(t *testing.T) {
	listing := event(30402, 1, `[["d","bench"]]`)
	bansPath := filepath.Join(t.TempDir(), "bans")
	elsewhere := filepath.Join(t.TempDir(), "bans")
	if err := os.WriteFile(elsewhere, nil, 0o600); err != nil {
		t.Fatal(err)
	}
	for _, test := range []struct {
		name   string
		bans   string
		dryRun bool
		// against is what the restore's last line says the import was checked against.
		against string
	}{
		{"the backup's copy, in a dry run", bansPath, true, "the backup's copy of the ban list at " + bansPath},
		{"the backup's copy", bansPath, false, "the backup's copy of the ban list at " + bansPath},
		{"a list kept elsewhere, in a dry run", elsewhere, true, "the ban list at " + elsewhere},
		{"a list kept elsewhere", elsewhere, false, "the ban list at " + elsewhere},
	} {
		t.Run(test.name, func(t *testing.T) {
			// Each restore finds the machine new, with nothing at the ban list's path.
			if err := os.Remove(bansPath); err != nil && !errors.Is(err, fs.ErrNotExist) {
				t.Fatal(err)
			}
			fake := newFake(t)
			var logged []string
			_, err := backup.Restore(context.Background(), backup.RestoreOptions{
				Archive: tarOf(t, handMadeArchive{"events.jsonl", tar.TypeReg, lines(listing)},
					handMadeArchive{"files" + bansPath, tar.TypeReg, ""}),
				Events: backup.Strfry{Binary: fake.binary}, Files: []string{bansPath}, Bans: test.bans,
				Now: func() time.Time { return madeAt }, Log: func(line string) { logged = append(logged, line) },
				DryRun: test.dryRun,
			})
			if err != nil {
				t.Fatal(err)
			}
			last := ""
			if len(logged) > 0 {
				last = logged[len(logged)-1]
			}
			if !strings.Contains(last, test.against) ||
				test.bans == elsewhere && strings.Contains(last, "the backup's copy") {
				t.Errorf("the restore's last line is %q, want it to say the import was checked against %s", last,
					test.against)
			}
		})
	}
}

// names are the names of what's in the folder at path.
func names(t *testing.T, path string) []string {
	t.Helper()
	entries, err := os.ReadDir(path)
	if err != nil {
		t.Fatal(err)
	}
	var found []string
	for _, e := range entries {
		found = append(found, e.Name())
	}
	return found
}
