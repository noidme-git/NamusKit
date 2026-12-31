package journal_test

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// record is what the tests keep in a journal.
type record struct {
	N    int    `json:"n"`
	Text string `json:"text,omitempty"`
}

// options are a journal's options in a test's folder, with randomness that's the same on every run.
func options(dir string) journal.Options {
	return journal.Options{Dir: dir, Name: "state", Random: testkit.Random("journal")}
}

// open opens the journal in dir, failing the test when it can't.
func open(t *testing.T, o journal.Options) *journal.Journal[record] {
	t.Helper()
	j, err := journal.Open[record](o)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	return j
}

// replayed is every record the journal replays, in order.
func replayed(t *testing.T, j *journal.Journal[record]) []record {
	t.Helper()
	var got []record
	if err := j.Replay(func(r record) error {
		got = append(got, r)
		return nil
	}); err != nil {
		t.Fatalf("Replay: %v", err)
	}
	return got
}

// numbered is records numbered from 1 to n.
func numbered(n int) []record {
	var records []record
	for i := 1; i <= n; i++ {
		records = append(records, record{N: i})
	}
	return records
}

func TestReplayGivesWhatWasAppendedInOrder(t *testing.T) {
	tests := []struct {
		name     string
		sessions [][]record // each opens the journal, appends its records and closes it
		want     []record
	}{
		{"nothing appended", [][]record{nil}, nil},
		{"one session", [][]record{numbered(3)}, numbered(3)},
		{"across reopening", [][]record{numbered(2), {{N: 3}}, nil, {{N: 4}, {N: 5}}}, numbered(5)},
		{"text JSON escapes", [][]record{{{N: 1, Text: "<a & b>\n\"q\"   é"}}},
			[]record{{N: 1, Text: "<a & b>\n\"q\"   é"}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			dir := t.TempDir()
			for _, session := range test.sessions {
				j := open(t, options(dir))
				for _, r := range session {
					if err := j.Append(r); err != nil {
						t.Fatalf("Append: %v", err)
					}
				}
				if got := replayed(t, j); !slices.Equal(got, prefixOf(test.want, got)) {
					t.Errorf("replayed before closing %v", got)
				}
				if err := j.Close(); err != nil {
					t.Fatalf("Close: %v", err)
				}
			}
			j := open(t, options(dir))
			defer j.Close()
			if got := replayed(t, j); !slices.Equal(got, test.want) {
				t.Errorf("replayed %v, want %v", got, test.want)
			}
		})
	}
}

// prefixOf is want cut to got's length, or want when got is longer.
func prefixOf(want, got []record) []record {
	return want[:min(len(got), len(want))]
}

func TestHeader(t *testing.T) {
	dir := t.TempDir()
	j := open(t, options(dir))
	generation, salt := j.Generation(), j.Salt()
	if err := j.Append(record{N: 1}); err != nil {
		t.Fatal(err)
	}
	j.Close()

	data, err := os.ReadFile(filepath.Join(dir, "state"))
	if err != nil {
		t.Fatal(err)
	}
	first, _, _ := bytes.Cut(data, []byte("\n"))
	var header struct {
		V    int    `json:"v"`
		Gen  string `json:"gen"`
		Salt string `json:"salt"`
	}
	decoder := json.NewDecoder(bytes.NewReader(first))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&header); err != nil {
		t.Fatalf("the first line %q isn't a header: %v", first, err)
	}
	if header.V != 1 || header.Gen != generation || header.Salt != base64.RawURLEncoding.EncodeToString(salt) {
		t.Errorf("header %+v, the journal says generation %q", header, generation)
	}
	if raw, err := base64.RawURLEncoding.DecodeString(header.Gen); err != nil || len(raw) != 16 {
		t.Errorf("generation %q isn't 16 bytes of base64url", header.Gen)
	}
	if len(salt) != 32 {
		t.Errorf("salt of %d bytes, want 32", len(salt))
	}
	if info, err := os.Stat(filepath.Join(dir, "state")); err != nil || info.Mode().Perm() != 0o600 {
		t.Errorf("the file's mode %v, want 0600", info.Mode().Perm())
	}

	reopened := open(t, journal.Options{Dir: dir, Name: "state", Random: testkit.Random("another")})
	defer reopened.Close()
	if reopened.Generation() != generation || !bytes.Equal(reopened.Salt(), salt) {
		t.Errorf("reopening changed the header")
	}
	other := open(t, journal.Options{Dir: t.TempDir(), Name: "state", Random: testkit.Random("another")})
	defer other.Close()
	if other.Generation() == generation || bytes.Equal(other.Salt(), salt) {
		t.Errorf("a new journal from other randomness has the same header")
	}
}

func TestOpenRefuses(t *testing.T) {
	tests := []struct {
		name  string
		files map[string]string
		o     func(dir string) journal.Options
		want  error
	}{
		{"an empty name", nil, func(dir string) journal.Options {
			return journal.Options{Dir: dir, Name: ""}
		}, journal.ErrName},
		{"a name with a slash", nil, func(dir string) journal.Options {
			return journal.Options{Dir: dir, Name: "a/b"}
		}, journal.ErrName},
		{"a name of the folder above", nil, func(dir string) journal.Options {
			return journal.Options{Dir: dir, Name: ".."}
		}, journal.ErrName},
		{"an empty file", map[string]string{"state": ""}, options, journal.ErrHeader},
		{"a file with no header line", map[string]string{"state": `{"v":1}`}, options, journal.ErrHeader},
		{"a header of another version", map[string]string{"state": `{"v":2,"gen":"AAAAAAAAAAAAAAAAAAAAAA",` +
			`"salt":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"}` + "\n"}, options, journal.ErrHeader},
		{"a header with a short salt", map[string]string{"state": `{"v":1,"gen":"AAAAAAAAAAAAAAAAAAAAAA",` +
			`"salt":"AAAA"}` + "\n"}, options, journal.ErrHeader},
		{"a header with a key given twice", map[string]string{"state": `{"v":1,"v":1,` +
			`"gen":"AAAAAAAAAAAAAAAAAAAAAA","salt":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"}` + "\n"},
			options, journal.ErrHeader},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if file, isFile := test.files["state"]; isFile {
				testkit.CheckSeeds(t, "FuzzReplay", []byte(file))
			}
			dir := testkit.TempDir(t, test.files)
			j, err := journal.Open[record](test.o(dir))
			if err == nil {
				j.Close()
			}
			if !errors.Is(err, test.want) {
				t.Errorf("Open: %v, want %v", err, test.want)
			}
		})
	}
}

func TestReplayStopsAtADamagedLine(t *testing.T) {
	tests := []struct {
		name   string
		damage func(t *testing.T, path string) // spoils the journal at path, which holds record 1
		line   string                          // what the error names
	}{
		{"a line of another type", func(t *testing.T, path string) {
			appendRaw(t, path, `{"n":"secret words"}`+"\n")
		}, "line 3"},
		{"a line that isn't JSON", func(t *testing.T, path string) {
			appendRaw(t, path, "secret words\n")
		}, "line 3"},
		{"a line with a key the record doesn't have", func(t *testing.T, path string) {
			appendRaw(t, path, `{"n":3,"secret":"words"}`+"\n")
		}, "line 3"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			dir := t.TempDir()
			path := filepath.Join(dir, "state")
			j := open(t, options(dir))
			defer j.Close()
			for _, r := range numbered(1) {
				if err := j.Append(r); err != nil {
					t.Fatal(err)
				}
			}
			test.damage(t, path)
			if file, err := os.ReadFile(path); err == nil {
				testkit.CheckSeeds(t, "FuzzReplay", file)
			}
			// The damage is in the middle: the journal goes on after it.
			j.Close()
			j = open(t, options(dir))
			if err := j.Append(record{N: 5}); err != nil {
				t.Fatal(err)
			}
			var got []record
			err := j.Replay(func(r record) error {
				got = append(got, r)
				return nil
			})
			if !errors.Is(err, journal.ErrDamaged) || errors.Is(err, journal.ErrShort) {
				t.Fatalf("Replay: %v, want %v alone", err, journal.ErrDamaged)
			}
			if !strings.Contains(err.Error(), test.line) || strings.Contains(err.Error(), "secret") {
				t.Errorf("Replay's error %q, want one naming %q and quoting nothing of the line", err, test.line)
			}
			if !slices.Equal(got, numbered(1)) {
				t.Errorf("Replay gave %v before the damaged line, want the record before it, %v", got, numbered(1))
			}
		})
	}
}

func TestReplayOfAFileCutShortGivesTheWholeLinesItStillHolds(t *testing.T) {
	// The journal holds its header, line 1, and records 1 to 3, lines 2 to 4, each {"n":…} and a newline: 8 bytes.
	tests := []struct {
		name string
		cut  int64 // how many bytes are cut off the file's end
		want []record
		line string // the first line the file no longer holds whole, as the error names it
	}{
		{"the last line removed", 8, numbered(2), "line 4"},
		{"the last line cut in the middle", 3, numbered(2), "line 4"},
		{"only the last newline removed", 1, numbered(2), "line 4"},
		{"every record removed", 3 * 8, nil, "line 2"},
		{"the header cut too", 3*8 + 10, nil, "line 1"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			dir := t.TempDir()
			path := filepath.Join(dir, "state")
			j := open(t, options(dir))
			defer j.Close()
			for _, r := range numbered(3) {
				if err := j.Append(r); err != nil {
					t.Fatal(err)
				}
			}
			info, err := os.Stat(path)
			if err != nil {
				t.Fatal(err)
			}
			if err := os.Truncate(path, info.Size()-test.cut); err != nil {
				t.Fatal(err)
			}
			var got []record
			err = j.Replay(func(r record) error {
				got = append(got, r)
				return nil
			})
			if !errors.Is(err, journal.ErrShort) || !errors.Is(err, journal.ErrDamaged) {
				t.Fatalf("Replay: %v, want %v, which is %v too", err, journal.ErrShort, journal.ErrDamaged)
			}
			if !strings.Contains(err.Error(), test.line) {
				t.Errorf("Replay's error %q, want one naming %q", err, test.line)
			}
			if !slices.Equal(got, test.want) {
				t.Errorf("Replay gave %v before the cut, want the whole records the file still holds, %v", got,
					test.want)
			}
		})
	}
}

func TestReplayOfAFileALineWasPutInWhileOpenEndsAtTheLastWholeLineWritten(t *testing.T) {
	// Another writer puts a line of 9 bytes in after record 1, then the journal appends record 3, of 8, after it. The
	// file's first bytes, as many as the journal wrote, end inside record 3: the line put in is cut short there.
	dir := t.TempDir()
	path := filepath.Join(dir, "state")
	j := open(t, options(dir))
	defer j.Close()
	if err := j.Append(record{N: 1}); err != nil {
		t.Fatal(err)
	}
	appendRaw(t, path, `{"n":22}`+"\n")
	if err := j.Append(record{N: 3}); err != nil {
		t.Fatal(err)
	}
	var got []record
	err := j.Replay(func(r record) error {
		got = append(got, r)
		return nil
	})
	if !errors.Is(err, journal.ErrShort) || !strings.Contains(err.Error(), "line 3") {
		t.Errorf("Replay: %v, want %v naming line 3", err, journal.ErrShort)
	}
	if !slices.Equal(got, numbered(1)) {
		t.Errorf("Replay gave %v, want only the record before the line put in, %v", got, numbered(1))
	}
}

func TestErrShortIsAKindOfErrDamagedAndNoOther(t *testing.T) {
	tests := []struct {
		target error
		want   bool
	}{
		{journal.ErrShort, true},
		{journal.ErrDamaged, true},
		{journal.ErrHeader, false},
		{journal.ErrName, false},
		{journal.ErrClosed, false},
	}
	for _, test := range tests {
		if got := errors.Is(journal.ErrShort, test.target); got != test.want {
			t.Errorf("errors.Is(ErrShort, %v) is %v, want %v", test.target, got, test.want)
		}
	}
	if errors.Is(journal.ErrDamaged, journal.ErrShort) {
		t.Errorf("ErrDamaged is taken for ErrShort: a damaged line isn't a file cut short")
	}
}

func TestEveryCallAfterCloseIsRefused(t *testing.T) {
	j := open(t, options(t.TempDir()))
	if err := j.Append(record{N: 1}); err != nil {
		t.Fatal(err)
	}
	if err := j.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	read := false
	calls := []struct {
		name string
		call func() error
	}{
		{"Append", func() error { return j.Append(record{N: 2}) }},
		{"Replay", func() error { return j.Replay(func(record) error { read = true; return nil }) }},
		{"Compact", func() error {
			return j.Compact(func(func(record) bool) { read = true })
		}},
		{"Close", j.Close},
	}
	for _, c := range calls {
		if err := c.call(); !errors.Is(err, journal.ErrClosed) {
			t.Errorf("%s after Close: %v, want %v", c.name, err, journal.ErrClosed)
		}
	}
	if read {
		t.Errorf("a call after Close read the journal or the snapshot")
	}
}
