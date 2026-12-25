package banfile_test

import (
	"bytes"
	"errors"
	"fmt"
	"net/netip"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// day is when the tests' entries are made, and their clocks start.
var day = time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)

// keyOf is the n-th key the tests ban, as 64 lowercase hex digits.
func keyOf(n int) string {
	return fmt.Sprintf("%064x", n)
}

// ban is a ban of the n-th key.
func ban(n int) bans.Entry {
	return bans.Entry{Subject: bans.Key, Value: keyOf(n), Why: "spam.repeat", Ticket: "T-1", At: day}
}

// keysOf are the keys of a list's entries, in its order.
func keysOf(l *bans.List) []string {
	var keys []string
	for _, e := range l.Entries() {
		keys = append(keys, e.Value)
	}
	return keys
}

// keysFrom are the keys the n-th of each number gives.
func keysFrom(numbers ...int) []string {
	var keys []string
	for _, n := range numbers {
		keys = append(keys, keyOf(n))
	}
	return keys
}

// lines is a log that keeps its lines.
type lines struct {
	lock sync.Mutex
	kept []string
}

func (l *lines) log(line string) {
	l.lock.Lock()
	defer l.lock.Unlock()
	l.kept = append(l.kept, line)
}

// banFile is the path of a ban file, not yet made, in a new folder.
func banFile(t *testing.T) string {
	return filepath.Join(testkit.TempDir(t, nil), "bans")
}

// read reads the file at path.
func read(t *testing.T, path string) []byte {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return data
}

// appendBytes appends data to the file at path, as a writer of its own would.
func appendBytes(t *testing.T, path string, data []byte) {
	t.Helper()
	file, err := os.OpenFile(path, os.O_WRONLY|os.O_APPEND, 0)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := file.Write(data); err != nil {
		t.Fatal(err)
	}
	if err := file.Close(); err != nil {
		t.Fatal(err)
	}
}

func TestAWriterKilledMidLineLeavesTheLastWholeEntry(t *testing.T) {
	path := banFile(t)
	if err := banfile.NewWriter(path, nil).Append(ban(1), ban(2)); err != nil {
		t.Fatal(err)
	}
	// A writer killed in the middle of its write leaves the start of its line, with no newline.
	next, err := bans.Parse(read(t, path)).Append(ban(3))
	if err != nil {
		t.Fatal(err)
	}
	appendBytes(t, path, next[:len(next)/2])
	testkit.CheckSeeds(t, "FuzzFile", read(t, path))

	clock := testkit.NewManualClock(day)
	reader, err := banfile.OpenReader(path, reload.Options{Now: clock.Now})
	if err != nil {
		t.Fatal(err)
	}
	if got, problems := keysOf(reader.List()), reader.List().Problems(); !slices.Equal(got, keysFrom(1, 2)) ||
		len(problems) != 0 {
		t.Errorf("read %d entries and %v, want the 2 whole ones and no problem", len(got), problems)
	}

	log := &lines{}
	if err := banfile.NewWriter(path, log.log).Append(ban(4)); err != nil {
		t.Fatal(err)
	}
	list := bans.Parse(read(t, path))
	if got := keysOf(list); !slices.Equal(got, keysFrom(1, 2, 4)) || len(list.Problems()) != 0 {
		t.Errorf("after the next writer: %d entries and %v, want 3, the last following the last whole one",
			len(got), list.Problems())
	}
	if len(log.kept) != 1 || !strings.Contains(log.kept[0], "torn") {
		t.Errorf("the next writer logged %q, want the torn line it dropped", log.kept)
	}
	clock.Advance(time.Second)
	if got := keysOf(reader.List()); !slices.Equal(got, keysFrom(1, 2, 4)) {
		t.Errorf("the reader, a second on: %d entries, want the 3 the file holds", len(got))
	}
}

func TestAWriterKeepsALastLineThatIsntTorn(t *testing.T) {
	tests := []struct {
		name    string
		spoil   func(data []byte) []byte // the list of keys 1 and 2, with its last line changed
		want    []bans.Problem           // the problems the file has after the next writer
		written string                   // what stays in the file, as a line
	}{
		{"a whole line that lost its newline, as an editor may save it", func(data []byte) []byte {
			return bytes.TrimSuffix(data, []byte("\n"))
		}, nil, ""},
		{"a line written by hand, with no newline", func(data []byte) []byte {
			return append(data, "written by hand"...)
		}, []bans.Problem{{Line: 3, Fault: bans.Unreadable}}, "written by hand\n"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			path := banFile(t)
			if err := banfile.NewWriter(path, nil).Append(ban(1), ban(2)); err != nil {
				t.Fatal(err)
			}
			spoiled := test.spoil(read(t, path))
			testkit.CheckSeeds(t, "FuzzFile", spoiled)
			if err := os.WriteFile(path, spoiled, 0o600); err != nil {
				t.Fatal(err)
			}
			log := &lines{}
			if err := banfile.NewWriter(path, log.log).Append(ban(3)); err != nil {
				t.Fatal(err)
			}
			data := read(t, path)
			list := bans.Parse(data)
			if got := keysOf(list); !slices.Equal(got, keysFrom(1, 2, 3)) || !slices.Equal(list.Problems(), test.want) {
				t.Errorf("after the next writer: %d entries and %v, want 3 and %v", len(got), list.Problems(),
					test.want)
			}
			if !bytes.Contains(data, []byte(test.written)) {
				t.Errorf("the next writer took out the line %q", test.written)
			}
			if len(log.kept) != 1 || strings.Contains(log.kept[0], "torn") || !strings.Contains(log.kept[0], "newline") ||
				strings.Contains(log.kept[0], "by hand") {
				t.Errorf("logged %q, want one line saying the writer ended the last line, without its text, and not "+
					"that it was torn", log.kept)
			}
		})
	}
}

func TestABadLineIsSkippedAndCounted(t *testing.T) {
	path := banFile(t)
	writer := banfile.NewWriter(path, nil)
	if err := writer.Append(ban(1), ban(2)); err != nil {
		t.Fatal(err)
	}
	appendBytes(t, path, []byte("written by hand\n"))
	if err := writer.Append(ban(3)); err != nil {
		t.Fatal(err)
	}
	testkit.CheckSeeds(t, "FuzzFile", read(t, path))
	clock := testkit.NewManualClock(day)
	log := &lines{}
	reader, err := banfile.OpenReader(path, reload.Options{Now: clock.Now, Log: log.log})
	if err != nil {
		t.Fatal(err)
	}
	want := []bans.Problem{{Line: 3, Fault: bans.Unreadable}}
	if got := keysOf(reader.List()); !slices.Equal(got, keysFrom(1, 2, 3)) ||
		!slices.Equal(reader.List().Problems(), want) {
		t.Errorf("read %d entries and %v, want 3 and %v", len(got), reader.List().Problems(), want)
	}
	if len(log.kept) != 1 || !strings.Contains(log.kept[0], "skipped 1 line") {
		t.Errorf("logged %q, want one line counting the line skipped", log.kept)
	}

	appendBytes(t, path, []byte("written by hand again\n"))
	clock.Advance(time.Second)
	reader.List()
	if !slices.ContainsFunc(log.kept[1:], func(line string) bool { return strings.Contains(line, "skipped 2 lines") }) {
		t.Errorf("logged %q, want the reload to count the 2 lines skipped", log.kept)
	}
	if slices.ContainsFunc(log.kept, func(line string) bool { return strings.Contains(line, "by hand") }) {
		t.Errorf("logged %q, which holds a line's text", log.kept)
	}
}

func TestAHundredThousandEntriesLoad(t *testing.T) {
	const count = 100_000
	entries := make([]bans.Entry, 0, count)
	for n := range count {
		e := ban(n)
		switch n % 4 {
		case 1:
			e.Subject = bans.Event
		case 2:
			e.Subject = bans.Hash
		case 3:
			address := netip.AddrFrom4([4]byte{10, byte(n >> 16), byte(n >> 8), byte(n)})
			e.Subject, e.Value = bans.Network, netip.PrefixFrom(address, 32).String()
		}
		entries = append(entries, e)
	}
	path := banFile(t)
	if err := banfile.NewWriter(path, nil).Append(entries...); err != nil {
		t.Fatal(err)
	}
	reader, err := banfile.OpenReader(path, reload.Options{Now: testkit.NewManualClock(day).Now})
	if err != nil {
		t.Fatal(err)
	}
	list := reader.List()
	if got := len(list.Entries()); got != count || len(list.Problems()) != 0 {
		t.Fatalf("loaded %d entries and %d problems, want %d and none", got, len(list.Problems()), count)
	}
	for n := 0; n < count; n += 997 {
		e := entries[n]
		value := e.Value
		if e.Subject == bans.Network {
			value = netip.MustParsePrefix(value).Addr().String()
		}
		if _, banned := list.Match(e.Subject, value, day); !banned {
			t.Errorf("entry %d, a ban of a %s, doesn't match", n, e.Subject)
		}
	}
}

func TestTwoWritersAtOnceKeepTheChain(t *testing.T) {
	path := banFile(t)
	var writers sync.WaitGroup
	for w := range 2 {
		writers.Go(func() {
			writer := banfile.NewWriter(path, nil)
			for n := range 20 {
				if err := writer.Append(ban(w*100 + n)); err != nil {
					t.Error(err)
					return
				}
			}
		})
	}
	writers.Wait()
	list := bans.Parse(read(t, path))
	if got := len(list.Entries()); got != 40 || len(list.Problems()) != 0 {
		t.Errorf("%d entries and %v, want 40, each following the one before", got, list.Problems())
	}
}

func TestAWriterMakesAFileOnlyItsOwnerMayRead(t *testing.T) {
	path := banFile(t)
	if err := banfile.NewWriter(path, nil).Append(ban(1)); err != nil {
		t.Fatal(err)
	}
	info, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	if mode := info.Mode().Perm(); mode != 0o600 {
		t.Errorf("made the file with mode %04o, want 0600: it may name networks, which are people's", mode)
	}
}

func TestARefusedEntryWritesNothing(t *testing.T) {
	path := banFile(t)
	writer := banfile.NewWriter(path, nil)
	if err := writer.Append(ban(1)); err != nil {
		t.Fatal(err)
	}
	before := read(t, path)
	refused := ban(3)
	refused.Why = "Not A Reason"
	if err := writer.Append(ban(2), refused); !errors.Is(err, bans.ErrWhy) {
		t.Fatalf("got %v, want %v", err, bans.ErrWhy)
	}
	if after := read(t, path); string(after) != string(before) {
		t.Errorf("the file went from %d bytes to %d, want it as it was", len(before), len(after))
	}
}

func TestOpenReaderRefusesAFileThatIsntThere(t *testing.T) {
	if _, err := banfile.OpenReader(banFile(t), reload.Options{}); !errors.Is(err, os.ErrNotExist) {
		t.Errorf("got %v, want %v: a reader never takes a missing file for an empty list", err, os.ErrNotExist)
	}
}

func TestAFileWithNoEntryIsntTakenForAList(t *testing.T) {
	tests := []struct {
		name    string
		spoil   func(data []byte) []byte // what is put at the path in place of a list of keys 1 and 2
		refused bool                     // whether the file's lines hold no entry
		keys    []string                 // the keys the reader bans after the change
	}{
		{"saved with CRLF line endings", func(data []byte) []byte {
			return bytes.ReplaceAll(data, []byte("\n"), []byte("\r\n"))
		}, true, keysFrom(1, 2)},
		{"another file put at the path", func([]byte) []byte {
			return []byte(`{"listen":"secret.example:443"}` + "\n")
		}, true, keysFrom(1, 2)},
		{"another file, with no newline, put at the path", func([]byte) []byte {
			return []byte(`{"listen":"secret.example:443"}`)
		}, true, keysFrom(1, 2)},
		{"the last line's newline taken off, as an editor may save it", func(data []byte) []byte {
			return bytes.TrimSuffix(data, []byte("\n"))
		}, false, keysFrom(1, 2)},
		{"the first line alone, its newline taken off", func(data []byte) []byte {
			return data[:bytes.IndexByte(data, '\n')]
		}, false, keysFrom(1)},
		{"every line edited", func(data []byte) []byte {
			return bytes.ReplaceAll(data, []byte("spam.repeat"), []byte("spam.secret"))
		}, true, keysFrom(1, 2)},
		{"an empty file", func([]byte) []byte { return nil }, false, nil},
		{"an empty line, as echo makes a new file", func([]byte) []byte { return []byte("\n") }, false, nil},
		{"one line edited of two", func(data []byte) []byte {
			return bytes.Replace(data, []byte("spam.repeat"), []byte("spam.secret"), 1)
		}, false, keysFrom(2)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			path := banFile(t)
			if err := banfile.NewWriter(path, nil).Append(ban(1), ban(2)); err != nil {
				t.Fatal(err)
			}
			clock := testkit.NewManualClock(day)
			log := &lines{}
			reader, err := banfile.OpenReader(path, reload.Options{Now: clock.Now, Log: log.log})
			if err != nil {
				t.Fatal(err)
			}
			spoiled := test.spoil(read(t, path))
			testkit.CheckSeeds(t, "FuzzFile", spoiled)
			if err := os.WriteFile(path, spoiled, 0o600); err != nil {
				t.Fatal(err)
			}
			if err := os.Chtimes(path, day.Add(time.Hour), day.Add(time.Hour)); err != nil {
				t.Fatal(err)
			}
			clock.Advance(time.Second)
			if got := keysOf(reader.List()); !slices.Equal(got, test.keys) {
				t.Errorf("the reader bans %d keys, want %d", len(got), len(test.keys))
			}
			kept := slices.ContainsFunc(log.kept, func(line string) bool {
				return strings.Contains(line, "kept the last good copy")
			})
			if kept != test.refused {
				t.Errorf("logged %q; want the last good copy kept: %v", log.kept, test.refused)
			}
			if slices.ContainsFunc(log.kept, func(line string) bool { return strings.Contains(line, "secret") }) {
				t.Errorf("logged %q, which holds what the file holds", log.kept)
			}

			_, err = banfile.OpenReader(path, reload.Options{})
			if refused := errors.Is(err, banfile.ErrUnreadable); refused != test.refused || !refused && err != nil {
				t.Errorf("OpenReader: %v; want it refused: %v", err, test.refused)
			}
			parsed, err := banfile.ParseFile("bans", spoiled, nil)
			if refused := errors.Is(err, banfile.ErrUnreadable); refused != test.refused || !refused && err != nil {
				t.Errorf("ParseFile: %v; want it refused: %v", err, test.refused)
			} else if !refused && !slices.Equal(keysOf(parsed), test.keys) {
				t.Errorf("ParseFile bans %d keys, want %d", len(keysOf(parsed)), len(test.keys))
			}
			err = banfile.NewWriter(path, nil).Append(ban(3))
			if refused := errors.Is(err, banfile.ErrUnreadable); refused != test.refused || !refused && err != nil {
				t.Errorf("Append: %v; want it refused: %v", err, test.refused)
			}
			if after := read(t, path); test.refused && !bytes.Equal(after, spoiled) {
				t.Errorf("a refused Append changed the file from %d bytes to %d", len(spoiled), len(after))
			}
		})
	}
}
