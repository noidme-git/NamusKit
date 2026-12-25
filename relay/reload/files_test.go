package reload_test

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// rulesFiles are the files of a value made from several, as a profile and the files it names are: a folder holding
// "profile" and "lists/words", with "lists/extra" read when it's there, and a folder elsewhere holding "catalogue".
type rulesFiles struct {
	folder, elsewhere string
	loads             int
}

// newRulesFiles writes the files, each holding its first text, at the time every test starts.
func newRulesFiles(t *testing.T) *rulesFiles {
	t.Helper()
	r := &rulesFiles{folder: testkit.TempDir(t, nil), elsewhere: testkit.TempDir(t, nil)}
	write(t, r.path("profile"), "p1", start)
	if err := os.Mkdir(filepath.Join(r.folder, "lists"), 0o700); err != nil {
		t.Fatal(err)
	}
	write(t, r.path("lists/words"), "w1", start)
	write(t, r.path("catalogue"), "c1", start)
	return r
}

// path is where the file named name is: "catalogue" in the folder elsewhere, and any other in the folder.
func (r *rulesFiles) path(name string) string {
	if name == "catalogue" {
		return filepath.Join(r.elsewhere, name)
	}
	return filepath.Join(r.folder, filepath.FromSlash(name))
}

// load reads "profile", "lists/words" and "lists/extra", when it's there, through the folder, and "catalogue" by its
// path, and gives their texts, each followed by a "+".
func (r *rulesFiles) load(files *reload.Files) (string, error) {
	r.loads++
	folder := files.Folder(r.folder)
	var text strings.Builder
	for _, name := range []string{"profile", "lists/words", "lists/extra"} {
		data, err := fs.ReadFile(folder, name)
		switch {
		case name == "lists/extra" && errors.Is(err, fs.ErrNotExist):
			continue
		case err != nil:
			return "", err
		}
		text.WriteString(string(data) + "+")
	}
	data, err := files.ReadFile(r.path("catalogue"))
	if err != nil {
		return "", err
	}
	return text.String() + string(data) + "+", nil
}

// openRules opens the value of r's files, named "rules", on a manual clock.
func openRules(t *testing.T, r *rulesFiles, log func(string)) (*reload.File[string], *testkit.ManualClock) {
	t.Helper()
	clock := testkit.NewManualClock(start)
	f, err := reload.OpenFiles("rules", r.load, reload.Options{Now: clock.Now, Log: log})
	if err != nil {
		t.Fatal(err)
	}
	return f, clock
}

func TestAValueOfSeveralFilesLoadsAgainWhenOneItsLoadReadChanges(t *testing.T) {
	tests := []struct {
		name   string
		change func(t *testing.T, r *rulesFiles)
		want   string
	}{
		{"the first file, read through the folder", func(t *testing.T, r *rulesFiles) {
			write(t, r.path("profile"), "p2", start.Add(time.Minute))
		}, "p2+w1+c1+"},
		{"a file beside it, read through the folder", func(t *testing.T, r *rulesFiles) {
			write(t, r.path("lists/words"), "w2", start.Add(time.Minute))
		}, "p1+w2+c1+"},
		{"a file elsewhere, read by its path", func(t *testing.T, r *rulesFiles) {
			write(t, r.path("catalogue"), "c2", start.Add(time.Minute))
		}, "p1+w1+c2+"},
		{"a file the load couldn't open, now there", func(t *testing.T, r *rulesFiles) {
			write(t, r.path("lists/extra"), "x1", start.Add(time.Minute))
		}, "p1+w1+x1+c1+"},
		{"nothing: each file's size and time the same", func(t *testing.T, r *rulesFiles) {
			write(t, r.path("lists/words"), "w1", start)
			write(t, r.path("catalogue"), "c1", start)
		}, "p1+w1+c1+"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			r := newRulesFiles(t)
			f, clock := openRules(t, r, nil)
			if got := f.Value(); got != "p1+w1+c1+" || r.loads != 1 {
				t.Fatalf("opened %q after %d loads, want p1+w1+c1+ after 1", got, r.loads)
			}
			test.change(t, r)
			clock.Advance(time.Second)
			loads := 2
			if test.want == "p1+w1+c1+" {
				loads = 1
			}
			if got := f.Value(); got != test.want || r.loads != loads {
				t.Errorf("a second on: %q after %d loads, want %q after %d", got, r.loads, test.want, loads)
			}
		})
	}
}

func TestAFailedLoadOfSeveralFilesWatchesTheFilesItRead(t *testing.T) {
	r := newRulesFiles(t)
	log := &lines{}
	f, clock := openRules(t, r, log.log)
	if err := os.Remove(r.path("lists/words")); err != nil {
		t.Fatal(err)
	}
	clock.Advance(time.Second)
	if got := f.Value(); got != "p1+w1+c1+" {
		t.Errorf("a file it needs gone: %q, want the last good copy, p1+w1+c1+", got)
	}
	if len(log.kept) != 1 || !strings.HasPrefix(log.kept[0], "reload rules: kept the last good copy: ") ||
		strings.Contains(log.kept[0], r.folder) {
		t.Fatalf("logged %q, want one line naming the value, without a folder", log.kept)
	}
	loads := r.loads
	for range 3 {
		clock.Advance(time.Second)
		f.Value()
	}
	if len(log.kept) != 1 || r.loads != loads {
		t.Errorf("3 seconds on, still gone: %d lines, %d loads; want it reported once, with no new load",
			len(log.kept), r.loads-loads)
	}
	write(t, r.path("lists/words"), "w2", start.Add(time.Hour))
	clock.Advance(time.Second)
	if got := f.Value(); got != "p1+w2+c1+" {
		t.Errorf("there again: %q, want p1+w2+c1+", got)
	}
	if len(log.kept) != 2 || log.kept[1] != "reload rules: loaded again" {
		t.Errorf("logged %q, want the failure, then reload rules: loaded again", log.kept)
	}
}
