package reload_test

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"syscall"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// start is when every test's clock starts, and the first time a test gives its file.
var start = time.Date(2026, 12, 24, 9, 0, 0, 0, time.UTC)

// refused is the text the test's loader refuses: a file that holds it doesn't load.
const refused = "refused: secret-looking-bytes"

// loader is a load function that counts its calls and gives a file's text, or refuses refused.
type loader struct {
	calls int
}

func (l *loader) load(data []byte) (string, error) {
	l.calls++
	if strings.HasPrefix(string(data), "refused") {
		return "", errors.New("reload_test: a file the loader refuses")
	}
	return string(data), nil
}

// lines is a log that keeps its lines.
type lines struct {
	kept []string
}

func (l *lines) log(line string) {
	l.kept = append(l.kept, line)
}

// write gives the file at path text and the modification time at.
func write(t *testing.T, path, text string, at time.Time) {
	t.Helper()
	if err := os.WriteFile(path, []byte(text), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.Chtimes(path, at, at); err != nil {
		t.Fatal(err)
	}
}

// opened makes a file named "list" in a new folder, holding text, and opens it on a manual clock.
func opened(t *testing.T, text string, o reload.Options) (*reload.File[string], string, *testkit.ManualClock,
	*loader) {
	t.Helper()
	path := filepath.Join(testkit.TempDir(t, nil), "list")
	write(t, path, text, start)
	clock := testkit.NewManualClock(start)
	o.Now = clock.Now
	l := &loader{}
	f, err := reload.Open(path, l.load, o)
	if err != nil {
		t.Fatal(err)
	}
	return f, path, clock, l
}

func TestAChangeLoadsAtMostOnceASecond(t *testing.T) {
	f, path, clock, l := opened(t, "one", reload.Options{})
	if got := f.Value(); got != "one" || l.calls != 1 {
		t.Fatalf("opened %q after %d loads, want one after 1", got, l.calls)
	}
	write(t, path, "two!", start.Add(time.Minute))
	if got := f.Value(); got != "one" {
		t.Errorf("at once: %q, want one: a look waits a second", got)
	}
	clock.Advance(999 * time.Millisecond)
	if got := f.Value(); got != "one" {
		t.Errorf("999 ms on: %q, want one", got)
	}
	clock.Advance(time.Millisecond)
	if got := f.Value(); got != "two!" || l.calls != 2 {
		t.Errorf("a second on: %q after %d loads, want two! after 2", got, l.calls)
	}
	for range 5 {
		clock.Advance(time.Second)
		f.Value()
		f.Value()
	}
	if l.calls != 2 {
		t.Errorf("%d loads over 5 seconds of a file that didn't change, want 2 in all", l.calls)
	}
}

// TestALoadThatWorksWritesNoLine: the log hears of a load that fails alone; a file loaded again writes no line, so a
// program's log holds what went wrong, and its counts what it did.
func TestALoadThatWorksWritesNoLine(t *testing.T) {
	log := &lines{}
	f, path, clock, l := opened(t, "one", reload.Options{Log: log.log})
	write(t, path, "two!", start.Add(time.Minute))
	clock.Advance(time.Second)
	if got := f.Value(); got != "two!" || l.calls != 2 {
		t.Fatalf("a second on: %q after %d loads, want two! after 2", got, l.calls)
	}
	if len(log.kept) != 0 {
		t.Errorf("logged %q for loads that worked, want no line", log.kept)
	}
}

func TestEveryIsTheLeastTimeBetweenLooks(t *testing.T) {
	f, path, clock, _ := opened(t, "one", reload.Options{Every: time.Minute})
	write(t, path, "two!", start.Add(time.Minute))
	clock.Advance(59 * time.Second)
	if got := f.Value(); got != "one" {
		t.Errorf("59 s on: %q, want one", got)
	}
	clock.Advance(time.Second)
	if got := f.Value(); got != "two!" {
		t.Errorf("a minute on: %q, want two!", got)
	}
}

func TestWhatCountsAsAChange(t *testing.T) {
	tests := []struct {
		name   string
		change func(t *testing.T, path string)
		want   string
	}{
		{"another size", func(t *testing.T, path string) {
			write(t, path, "longer", start)
		}, "longer"},
		{"another modification time", func(t *testing.T, path string) {
			write(t, path, "two", start.Add(time.Second))
		}, "two"},
		{"another file renamed over it, its size and time the same", func(t *testing.T, path string) {
			beside := path + ".new"
			write(t, beside, "two", start)
			if err := os.Rename(beside, path); err != nil {
				t.Fatal(err)
			}
		}, "two"},
		{"nothing: the same size and time", func(t *testing.T, path string) {
			write(t, path, "one", start)
		}, "one"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			f, path, clock, l := opened(t, "one", reload.Options{})
			test.change(t, path)
			clock.Advance(time.Second)
			loads := 1
			if test.want != "one" {
				loads = 2
			}
			if got := f.Value(); got != test.want || l.calls != loads {
				t.Errorf("got %q after %d loads, want %q after %d", got, l.calls, test.want, loads)
			}
		})
	}
}

func TestASignalLoadsTheFileAtTheNextValue(t *testing.T) {
	signals := make(chan os.Signal, 1)
	f, path, _, l := opened(t, "one", reload.Options{Signals: signals})
	write(t, path, "two", start) // the same size and time: a look at the file sees no change
	if got := f.Value(); got != "one" {
		t.Fatalf("before the signal: %q, want one", got)
	}
	signals <- syscall.SIGHUP
	if got := f.Value(); got != "two" || l.calls != 2 {
		t.Errorf("after the signal, with no time gone: %q after %d loads, want two after 2", got, l.calls)
	}
	if got := f.Value(); got != "two" || l.calls != 2 {
		t.Errorf("after the signal was taken: %q after %d loads, want two after 2", got, l.calls)
	}
}

func TestAFailedLoadKeepsTheLastGoodCopy(t *testing.T) {
	tests := []struct {
		name  string
		spoil func(t *testing.T, path string)
	}{
		{"a file the loader refuses", func(t *testing.T, path string) {
			write(t, path, refused, start.Add(time.Minute))
		}},
		{"a file that's gone", func(t *testing.T, path string) {
			if err := os.Remove(path); err != nil {
				t.Fatal(err)
			}
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			log := &lines{}
			f, path, clock, l := opened(t, "one", reload.Options{Log: log.log})
			test.spoil(t, path)
			clock.Advance(time.Second)
			if got := f.Value(); got != "one" {
				t.Errorf("after it broke: %q, want the last good copy, one", got)
			}
			if len(log.kept) != 1 || !strings.Contains(log.kept[0], "list") ||
				strings.Contains(log.kept[0], filepath.Dir(path)) {
				t.Fatalf("logged %q, want one line naming the file, without its folder", log.kept)
			}
			loads := l.calls
			for range 3 {
				clock.Advance(time.Second)
				f.Value()
			}
			if len(log.kept) != 1 || l.calls != loads {
				t.Errorf("3 seconds on, still broken: %d lines, %d loads; want it reported once, with no new "+
					"load", len(log.kept), l.calls-loads)
			}
			write(t, path, "two", start.Add(time.Hour))
			clock.Advance(time.Second)
			if got := f.Value(); got != "two" {
				t.Errorf("mended: %q, want two", got)
			}
			if slices.ContainsFunc(log.kept, func(line string) bool { return strings.Contains(line, "secret") }) {
				t.Errorf("logged %q, which holds what the file held", log.kept)
			}
		})
	}
}

func TestValueFromSeveralGoroutinesAtOnce(t *testing.T) {
	f, path, clock, _ := opened(t, "one", reload.Options{})
	var readers sync.WaitGroup
	for range 8 {
		readers.Go(func() {
			for range 200 {
				if got := f.Value(); got != "one" && got != "two!" {
					t.Errorf("got %q, want one or two!", got)
					return
				}
			}
		})
	}
	write(t, path, "two!", start.Add(time.Minute))
	clock.Advance(time.Second)
	readers.Wait()
	if got := f.Value(); got != "two!" {
		t.Errorf("after the readers: %q, want two!", got)
	}
}

func TestASignalReportsAFileThatStaysBroken(t *testing.T) {
	signals := make(chan os.Signal, 1)
	log := &lines{}
	f, path, clock, _ := opened(t, "one", reload.Options{Signals: signals, Log: log.log})
	write(t, path, refused, start.Add(time.Minute))
	clock.Advance(time.Second)
	f.Value()
	signals <- syscall.SIGHUP
	if got := f.Value(); got != "one" || len(log.kept) != 2 {
		t.Errorf("after a signal: %q with %d lines, want one, reported again", got, len(log.kept))
	}
}

func TestOpenRefuses(t *testing.T) {
	tests := []struct {
		name  string
		text  string // the file's text; "" for no file
		every time.Duration
		want  error // the refusal; nil for the loader's own
	}{
		{"a file the loader refuses: there's no good copy to keep", refused, 0, nil},
		{"a file that isn't there", "", 0, os.ErrNotExist},
		{"a time between looks below zero", "one", -time.Second, reload.ErrEvery},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			path := filepath.Join(testkit.TempDir(t, nil), "list")
			if test.text != "" {
				write(t, path, test.text, start)
			}
			l := &loader{}
			f, err := reload.Open(path, l.load, reload.Options{Every: test.every})
			if err == nil || f != nil || test.want != nil && !errors.Is(err, test.want) {
				t.Fatalf("got %v, want a refusal, %v", err, test.want)
			}
			if strings.Contains(err.Error(), "secret") {
				t.Errorf("the refusal %q holds what the file held", err)
			}
		})
	}
}

func TestDescribeGivesAFilesErrorWithoutItsPath(t *testing.T) {
	notThere := &fs.PathError{Op: "open", Path: "/srv/relay/profile.json", Err: fs.ErrNotExist}
	plain := errors.New("a fault the loader found")
	for _, each := range []struct {
		name string
		err  error
		want string
		is   error // an error the description still wraps
	}{
		{"opening a file", notThere, "open: file does not exist", fs.ErrNotExist},
		{"renaming one", &os.LinkError{Op: "rename", Old: "/srv/relay/state/journal.new",
			New: "/srv/relay/state/journal", Err: fs.ErrPermission}, "rename: permission denied", fs.ErrPermission},
		{"opening one, behind words that name its path", fmt.Errorf("loading /srv/relay/profile.json: %w", notThere),
			"open: file does not exist", fs.ErrNotExist},
		{"any other error, as it is", plain, "a fault the loader found", plain},
	} {
		t.Run(each.name, func(t *testing.T) {
			got := reload.Describe(each.err)
			if got.Error() != each.want || !errors.Is(got, each.is) {
				t.Errorf("described %q as %q, want %q, wrapping %v", each.err, got, each.want, each.is)
			}
		})
	}
}
