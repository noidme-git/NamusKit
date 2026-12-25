package journal_test

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"testing"

	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// headerByTheDoc reads a journal file's header as the package's doc gives it, apart from the code: the first line,
// ended by a newline, holding one JSON object of "v", 1, "gen" and "salt" with no other key and none twice, its
// generation 16 bytes and its salt 32, each as base64url with no padding, written as base64url writes those bytes.
// It gives the generation as text and the salt's bytes, and whether the header reads.
func headerByTheDoc(data []byte) (generation string, salt []byte, reads bool) {
	line, _, ended := bytes.Cut(data, []byte("\n"))
	var fields map[string]json.RawMessage
	if read := testkit.ReadJSON(line); !ended || !read.IsOneValue || read.HasDuplicateKey ||
		json.Unmarshal(line, &fields) != nil || len(fields) != 3 {
		return "", nil, false
	}
	var v int
	var gen, saltText string
	if json.Unmarshal(fields["v"], &v) != nil || v != 1 || json.Unmarshal(fields["gen"], &gen) != nil ||
		json.Unmarshal(fields["salt"], &saltText) != nil {
		return "", nil, false
	}
	generationBytes, genErr := base64.RawURLEncoding.DecodeString(gen)
	salt, saltErr := base64.RawURLEncoding.DecodeString(saltText)
	if genErr != nil || saltErr != nil || len(generationBytes) != 16 || len(salt) != 32 ||
		base64.RawURLEncoding.EncodeToString(generationBytes) != gen ||
		base64.RawURLEncoding.EncodeToString(salt) != saltText {
		return "", nil, false
	}
	return gen, salt, true
}

// recordLine is what the doc says a line that is a record surely is, or surely isn't: a record as encoding/json
// writes one, with no escapes for HTML, is one; a line that isn't one JSON value with no key twice, or that
// encoding/json can't read into a record with no key it doesn't know, isn't one. Of any other line, strict's reading
// decides (a key in another case, null).
type recordLine int

const (
	unsure recordLine = iota
	isRecord
	isNotRecord
)

// readRecordLine reads line as recordLine says.
func readRecordLine(line []byte) recordLine {
	var r record
	decoder := json.NewDecoder(bytes.NewReader(line))
	decoder.DisallowUnknownFields()
	if read := testkit.ReadJSON(line); !read.IsOneValue || read.HasDuplicateKey || decoder.Decode(&r) != nil {
		return isNotRecord
	}
	var written bytes.Buffer
	encoder := json.NewEncoder(&written)
	encoder.SetEscapeHTML(false)
	if encoder.Encode(r) == nil && bytes.Equal(bytes.TrimSuffix(written.Bytes(), []byte("\n")), line) {
		return isRecord
	}
	return unsure
}

// replayReports are what Open logs and Replay's error says about a journal named "state", by the doc: a count or a
// line's number, and never a record or the salt.
type replayReports struct {
	torn, damaged *regexp.Regexp
}

// newReplayReports compiles the reports.
func newReplayReports() replayReports {
	return replayReports{
		torn:    regexp.MustCompile(`^journal state: dropped a torn last line of ([0-9]+) bytes, which a crash cut short$`),
		damaged: regexp.MustCompile(`^journal state: line ([0-9]+): journal: a line that isn't a record$`),
	}
}

// FuzzReplay opens any bytes as a journal's file and holds Open, Replay and Append to the package's doc, apart from
// the code (checkOpen, checkReplay): a file whose header doesn't read is refused, with ErrHeader; a last line with
// no newline is dropped and logged, with its length alone; Replay gives the records the lines after the header hold,
// in order, and stops at the first line that isn't one, with ErrDamaged naming its number alone, never skipping it;
// and a record appended after it replays after them, or behind the same damaged line. Its seeds hold the files the
// unit tables open, and hand-made ones.
func FuzzReplay(f *testing.F) {
	const header = `{"v":1,"gen":"AAAAAAAAAAAAAAAAAAAAAA","salt":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"}` + "\n"
	testkit.CheckSeeds(f, f.Name(),
		[]byte(header+`{"n":1}`+"\n"+`{"n":2,"text":"<b> & é"}`+"\n"),
		[]byte(header+`{"n":1}`+"\n"+"null\n"+`{"n":3}`+"\n"),
		[]byte(header+`{"N":1}`+"\n"),
		[]byte(header+`{"n":1}`+"\n\n"+`{"n":3}`+"\n"),
		[]byte(header+`{"n":1}`+"\r\n"),
		[]byte(header+`{ "n" : 1 , "text" : "\u0041" }`+"\n"+`{"n":2}`),
		[]byte(`{"v":1,"gen":"AAAAAAAAAAAAAAAAAAAAAB","salt":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"}`+"\n"),
		[]byte(`{"v":1,"gen":"\u0041AAAAAAAAAAAAAAAAAAAAA","salt":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"}`+"\n"),
		[]byte(`{"v":1.0,"gen":"AAAAAAAAAAAAAAAAAAAAAA","salt":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"}`+"\n"),
		[]byte(`{"V":1,"gen":"AAAAAAAAAAAAAAAAAAAAAA","salt":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"}`+"\n"),
	)
	said := newReplayReports()
	f.Fuzz(func(t *testing.T, data []byte) {
		dir := testkit.TempDir(t, map[string]string{"state": string(data)})
		var logged []string
		o := options(dir)
		o.Log = func(line string) { logged = append(logged, line) }
		j, err := journal.Open[record](o)
		whole := checkOpen(t, said, dir, data, j, err, logged)
		if j == nil {
			return
		}
		defer j.Close()
		records, damaged := checkReplay(t, said, whole, j)
		appended := record{N: 99, Text: "appended"}
		if err := j.Append(appended); err != nil {
			t.Fatalf("Append: %v", err)
		}
		again, err := replayAll(j)
		switch {
		case damaged == nil && (err != nil || !slices.Equal(again, append(records, appended))):
			t.Errorf("after Append, Replay gave %d records and %v; want %d and none", len(again), err, len(records)+1)
		case damaged != nil && (errorText(err) != damaged.Error() || !slices.Equal(again, records)):
			t.Errorf("after Append, Replay gave %d records and %v; want %d and %v", len(again), err, len(records),
				damaged)
		}
	})
}

// checkOpen holds Open to the doc: a file whose header doesn't read (headerByTheDoc) is refused with ErrHeader and
// logs nothing; any other opens with the header's generation and salt, and a last line with no newline is cut off the
// file and logged once, by its length alone. It gives the file's whole lines, which the journal keeps.
func checkOpen(t *testing.T, said replayReports, dir string, data []byte, j *journal.Journal[record], err error,
	logged []string) []byte {
	t.Helper()
	generation, salt, reads := headerByTheDoc(data)
	if !reads {
		if !errors.Is(err, journal.ErrHeader) || j != nil || len(logged) != 0 {
			t.Errorf("Open of a file whose header doesn't read: %v, and logged %q; want %v", err, logged,
				journal.ErrHeader)
		}
		return nil
	}
	if err != nil {
		t.Fatalf("Open of a file whose header reads: %v", err)
	}
	if j.Generation() != generation || !bytes.Equal(j.Salt(), salt) {
		t.Errorf("Open read the generation %q and a salt of %d bytes; the header gives %q", j.Generation(),
			len(j.Salt()), generation)
	}
	whole := data[:bytes.LastIndexByte(data, '\n')+1]
	switch torn := len(data) - len(whole); {
	case torn == 0 && len(logged) != 0:
		t.Errorf("logged %q for a file that ends with a newline", logged)
	case torn > 0 && (len(logged) != 1 || said.torn.FindStringSubmatch(logged[0]) == nil ||
		said.torn.FindStringSubmatch(logged[0])[1] != strconv.Itoa(torn)):
		t.Errorf("logged %q; want one line dropping a torn last line of %d bytes", logged, torn)
	}
	if kept, err := os.ReadFile(filepath.Join(dir, "state")); err != nil || !bytes.Equal(kept, whole) {
		t.Errorf("Open left the file %d bytes long; want its %d bytes of whole lines", len(kept), len(whole))
	}
	return whole
}

// checkReplay holds Replay to the doc over a journal whose file is whole, its whole lines: it gives, in order, what
// encoding/json reads in each line after the header, up to the first that isn't a record, which it stops at with
// ErrDamaged, naming its number alone; a line that is surely a record never stops it, and one surely not never passes
// (readRecordLine). It gives the records and the error.
func checkReplay(t *testing.T, said replayReports, whole []byte, j *journal.Journal[record]) ([]record, error) {
	t.Helper()
	records, err := replayAll(j)
	lines := bytes.SplitAfter(whole, []byte("\n"))
	lines = lines[1 : len(lines)-1] // the lines after the header, each with its newline
	stop := len(lines)              // the index in lines of the line Replay stopped at
	if err != nil {
		match := said.damaged.FindStringSubmatch(err.Error())
		number := 0
		if match != nil {
			number, _ = strconv.Atoi(match[1])
		}
		if !errors.Is(err, journal.ErrDamaged) || errors.Is(err, journal.ErrShort) || number < 2 ||
			number-2 >= len(lines) {
			t.Fatalf("Replay: %v; want %v naming one of the %d lines after the header", err, journal.ErrDamaged,
				len(lines))
		}
		stop = number - 2
		if readRecordLine(bytes.TrimSuffix(lines[stop], []byte("\n"))) == isRecord {
			t.Errorf("Replay stopped at line %d, a record as encoding/json writes one", number)
		}
	}
	if len(records) != stop {
		t.Fatalf("Replay gave %d records before stopping at the line after the header at %d", len(records), stop)
	}
	for index, line := range lines[:stop] {
		line = bytes.TrimSuffix(line, []byte("\n"))
		var read record
		if readRecordLine(line) == isNotRecord || json.Unmarshal(line, &read) != nil || read != records[index] {
			t.Errorf("Replay gave %+v for line %d; encoding/json reads %+v in it", records[index], index+2, read)
		}
	}
	return records, err
}

// replayAll is every record the journal replays, in order, and the error Replay stops with.
func replayAll(j *journal.Journal[record]) ([]record, error) {
	var got []record
	err := j.Replay(func(r record) error {
		got = append(got, r)
		return nil
	})
	return got, err
}

// errorText is err's text; "" for nil.
func errorText(err error) string {
	if err == nil {
		return ""
	}
	return err.Error()
}
