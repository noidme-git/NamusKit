package casejournal_test

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"errors"
	"os"
	"reflect"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// problems are the problems a *Break names, as Error renders them after "casejournal: line N: ".
const problems = `(a line that isn't one the store writes|a line whose hash isn't its own: it was changed|` +
	`a line that doesn't follow the one before it|a checkpoint the audit key didn't sign|` +
	`a journal that doesn't end with the last line written)`

// openReports are what Open's errors and log say about a journal, by the doc: a line's number and its problem, or a
// count, and never a line, a case or a key.
type openReports struct {
	broken, torn, unsigned *regexp.Regexp
}

// newOpenReports compiles the reports.
func newOpenReports() openReports {
	return openReports{
		broken: regexp.MustCompile(`^casejournal: line ([0-9]+): ` + problems + `$`),
		torn:   regexp.MustCompile(`^journal cases: dropped a torn last line of [0-9]+ bytes, which a crash cut short$`),
		unsigned: regexp.MustCompile(`^casejournal: lines after the last checkpoint, taken unsigned for the next to ` +
			`sign: ([0-9]+)$`),
	}
}

// chainLine is the chain's part of a line, as encoding/json reads it, by the keys the package's doc gives.
type chainLine struct {
	Seq  uint64 `json:"seq"`
	Prev string `json:"prev"`
	At   int64  `json:"at"`
	Op   string `json:"op"`
	Hash string `json:"hash"`
}

// point is where the line stands in the chain.
func (l chainLine) point() casejournal.Point {
	return casejournal.Point{Seq: l.Seq, At: time.Unix(l.At, 0).UTC(), Hash: l.Hash}
}

// chainOf reads the chain's part of each line after the header in a journal's whole lines; ok is false when a line
// doesn't read so.
func chainOf(whole []byte) (chain []chainLine, ok bool) {
	lines := bytes.SplitAfter(whole, []byte("\n"))
	for _, text := range lines[1 : len(lines)-1] {
		var l chainLine
		if json.Unmarshal(text, &l) != nil {
			return nil, false
		}
		chain = append(chain, l)
	}
	return chain, true
}

// storeOptions are a store's options in dir, on a clock at start, with the audit key, logging to log.
func storeOptions(dir string, key keyfile.Key, log *[]string) casejournal.Options {
	clock := testkit.NewManualClock(start)
	return casejournal.Options{Dir: dir, Name: "cases", Now: clock.Now, AuditKey: key,
		Random: testkit.Random("casejournal"), Log: func(line string) { *log = append(*log, line) }}
}

// FuzzOpen opens any bytes as a store's journal and holds Open to the package's doc, apart from the code: it refuses
// a journal whose header doesn't read with package journal's ErrHeader, and one that doesn't check with a *Break
// naming one of its lines by its number and one of the five problems, never its text (checkBreak); a journal it opens
// checks from its first line to its last, each following the one before by its number and prev, as encoding/json
// reads them, and Open logs how many lines after its last checkpoint it took unsigned; and after Close, which signs
// them, it opens again with nothing unsigned (checkOpened). Its seeds hold every journal a unit test writes.
func FuzzOpen(f *testing.F) {
	key := auditKey(f, "audit")
	testkit.CheckSeeds(f, f.Name())
	said := newOpenReports()
	f.Fuzz(func(t *testing.T, data []byte) {
		dir := testkit.TempDir(t, map[string]string{"cases": string(data)})
		var logged []string
		store, err := casejournal.Open(storeOptions(dir, key, &logged))
		whole := data[:bytes.LastIndexByte(data, '\n')+1]
		if err != nil {
			checkBreak(t, said, err, 2, bytes.Count(whole, []byte("\n"))+1)
			checkLogged(t, said, logged, 0)
			return
		}
		checkOpened(t, said, dir, key, whole, store, logged)
	})
}

// checkBreak holds Open's refusal to the doc: package journal's ErrHeader, or a *Break at a line from first to last,
// of one of the five problems, which renders with the line's number alone.
func checkBreak(t *testing.T, said openReports, err error, first, last int) {
	t.Helper()
	if errors.Is(err, journal.ErrHeader) {
		return
	}
	found, isBreak := errors.AsType[*casejournal.Break](err)
	match := said.broken.FindStringSubmatch(err.Error())
	if !isBreak || match == nil || match[1] != strconv.Itoa(found.Line) || found.Line < first || found.Line > last {
		t.Errorf("Open: %v; want %v, or a *Break at a line from %d to %d", err, journal.ErrHeader, first, last)
	}
}

// checkLogged holds Open's log to the doc: package journal's line for a torn last line, and a count of the lines
// taken unsigned when there are any, unsigned of them; nothing else.
func checkLogged(t *testing.T, said openReports, logged []string, unsigned uint64) {
	t.Helper()
	counted := false
	for _, line := range logged {
		match := said.unsigned.FindStringSubmatch(line)
		switch {
		case match != nil && !counted && match[1] == strconv.FormatUint(unsigned, 10) && unsigned > 0:
			counted = true
		case match == nil && said.torn.MatchString(line):
		default:
			t.Errorf("logged %q; want at most a torn line's length, and %d lines taken unsigned", line, unsigned)
		}
	}
	if unsigned > 0 && !counted {
		t.Errorf("logged %q; want the %d lines taken unsigned counted", logged, unsigned)
	}
}

// checkOpened holds an opened store to the doc: Verify reports every line of the journal checking, the last the
// journal's last and the checkpoint its last, each line following the one before as encoding/json reads them; Open
// logged the lines after that checkpoint; and the journal opens again after Close, which signs them, with every line
// and its closing checkpoint checking and nothing unsigned.
func checkOpened(t *testing.T, said openReports, dir string, key keyfile.Key, whole []byte, store *casejournal.Store,
	logged []string) {
	t.Helper()
	report, err := store.Verify()
	chain, readable := chainOf(whole)
	if err != nil || !readable || report.Lines != len(chain) {
		t.Fatalf("Verify of a journal Open took: %v, %d lines of %d, readable %v", err, report.Lines, len(chain),
			readable)
	}
	var last, checkpoint casejournal.Point
	for index, l := range chain {
		follows := l.Seq == 1 && l.Prev == strings.Repeat("0", 64) || l.Op == "checkpoint"
		if index > 0 {
			follows = l.Seq == chain[index-1].Seq+1 && l.Prev == chain[index-1].Hash
		}
		if !follows {
			t.Errorf("line %d, taken, doesn't follow the line before it", index+2)
		}
		if last = l.point(); l.Op == "checkpoint" {
			checkpoint = last
		}
	}
	if report.Last != last || report.Checkpoint != checkpoint {
		t.Errorf("Verify reported %+v; want the last line %+v and the last checkpoint %+v", report, last, checkpoint)
	}
	checkLogged(t, said, logged, last.Seq-checkpoint.Seq)
	closeStore(t, store)
	var again []string
	reopened, err := casejournal.Open(storeOptions(dir, key, &again))
	if err != nil {
		t.Fatalf("Open after Close: %v", err)
	}
	defer reopened.Close()
	closed, err := reopened.Verify()
	signed := map[bool]int{true: 1}[last.Seq != checkpoint.Seq]
	if err != nil || closed.Lines != report.Lines+signed || closed.Checkpoint != closed.Last || len(again) != 0 {
		t.Errorf("after Close: %+v, %v, and logged %q; want %d lines, the last a checkpoint, and nothing logged",
			closed, err, again, report.Lines+signed)
	}
}

// tamper is an edit of a journal in place, which keeps its length: the first two bytes of edit, big-endian, are
// where it starts, as a place in the journal, and the rest are written there, as far as the journal goes.
func tamper(data, edit []byte) []byte {
	if len(edit) < 3 {
		return slices.Clone(data)
	}
	at := int(binary.BigEndian.Uint16(edit)) % len(data)
	tampered := slices.Clone(data)
	copy(tampered[at:], edit[2:])
	return tampered
}

// tamperAt is an edit that writes text at the place at of a journal.
func tamperAt(at int, text string) []byte {
	return append(binary.BigEndian.AppendUint16(nil, uint16(at)), text...)
}

// FuzzTamper edits, in place, the journal checkpointed writes (its checkpoints signed by the audit key, its last line
// after them) and holds Open to the chain's promise, apart from the code: no line changed is ever taken. Open either
// refuses the journal, at the first line the edit changed or after it, or opens it with every line it took one the
// store wrote: Verify reports a last line that is the journal's own at its number, every line from the first up to
// it, and the journal's last checkpoint up to it, and each line it took means what the store's line at its number
// does (sameMeaning). A journal shorter than the store wrote, as an edit that turns a
// newline into something else, and so the lines from there on into a torn last line, makes, is taken up to there, as
// the doc says the file alone can't show lines removed from its end. The header, which package journal reads and no
// hash covers, holds nothing the store reads, so an edit that leaves it a header changes nothing the store takes. Its
// seeds hold an edit of each kind.
func FuzzTamper(f *testing.F) {
	h := newHarness(f)
	store := checkpointed(f, h)
	original, err := os.ReadFile(h.path())
	if err != nil {
		f.Fatal(err)
	}
	closeStore(f, store)
	chain, _ := chainOf(original)
	firstMove := bytes.Index(original, []byte(`"actor":"staff:alice"`))
	testkit.CheckSeeds(f, f.Name(),
		tamperAt(firstMove+16, "x"), tamperAt(bytes.Index(original, []byte(`"seq":3`))+6, "4"),
		tamperAt(bytes.Index(original, []byte(`"sig":"`))+20, "0"), tamperAt(firstMove, "\n"),
		tamperAt(bytes.Index(original, []byte(`"to":"reviewing"`))+6, "decided  "),
		tamperAt(len(original)-1, "}"), tamperAt(8, "B"), tamperAt(2, "V"),
		tamperAt(bytes.Index(original, []byte(`"gen":"`))+7, "Q"),
	)
	key := h.key
	said := newOpenReports()
	f.Fuzz(func(t *testing.T, edit []byte) {
		tampered := tamper(original, edit)
		dir := testkit.TempDir(t, map[string]string{"cases": string(tampered)})
		var logged []string
		store, err := casejournal.Open(storeOptions(dir, key, &logged))
		changed := len(tampered) // where the first byte the edit changed is; the end for none
		for at := range tampered {
			if tampered[at] != original[at] {
				changed = at
				break
			}
		}
		firstChanged := bytes.Count(tampered[:changed], []byte("\n")) + 1
		if err != nil {
			if errors.Is(err, journal.ErrHeader) && firstChanged != 1 {
				t.Errorf("Open: %v, of a journal whose header the edit left as it was", err)
			}
			checkBreak(t, said, err, firstChanged, bytes.Count(tampered, []byte("\n"))+1)
			return
		}
		defer store.Close()
		report, err := store.Verify()
		var mark casejournal.Point
		for _, l := range chain[:min(int(report.Last.Seq), len(chain))] {
			if l.Op == "checkpoint" {
				mark = l.point()
			}
		}
		switch {
		case err != nil:
			t.Errorf("Verify of a journal Open took: %v", err)
		case report.Lines == 0 && (report.Last != casejournal.Point{} || report.Checkpoint != casejournal.Point{}):
			t.Errorf("Verify reported %+v of no line", report)
		case report.Lines > 0 && (report.Last.Seq > uint64(len(chain)) ||
			report.Last != chain[report.Last.Seq-1].point()):
			t.Errorf("Open took a journal whose last line is %+v, which the store never wrote", report.Last)
		case report.Lines != int(report.Last.Seq) || report.Checkpoint != mark:
			t.Errorf("Verify reported %+v; want every line up to the last, and the checkpoint %+v", report, mark)
		case changed == len(tampered) && report.Last != chain[len(chain)-1].point():
			t.Errorf("Open of the journal as the store wrote it took it up to %+v", report.Last)
		}
		taken, own := bytes.Split(tampered, []byte("\n")), bytes.Split(original, []byte("\n"))
		for number := 2; number <= min(report.Lines+1, len(own)-1); number++ {
			if !sameMeaning(taken[number-1], own[number-1]) {
				t.Errorf("Open took line %d, which the edit changed", number)
			}
		}
	})
}

// sameMeaning reports whether two lines mean the same, by the package's doc: the same keys, each with the same value
// as encoding/json reads it, however spaced, ordered or escaped; but for "data", whose bytes count, with only the
// spaces between its parts removed.
func sameMeaning(a, b []byte) bool {
	var fieldsA, fieldsB map[string]json.RawMessage
	if json.Unmarshal(a, &fieldsA) != nil || json.Unmarshal(b, &fieldsB) != nil || len(fieldsA) != len(fieldsB) {
		return false
	}
	for key, valueA := range fieldsA {
		valueB, found := fieldsB[key]
		var readA, readB any
		switch {
		case !found:
			return false
		case key == "data":
			var compactA, compactB bytes.Buffer
			if json.Compact(&compactA, valueA) != nil || json.Compact(&compactB, valueB) != nil ||
				!bytes.Equal(compactA.Bytes(), compactB.Bytes()) {
				return false
			}
		case decodeNumbers(valueA, &readA) != nil || decodeNumbers(valueB, &readB) != nil ||
			!reflect.DeepEqual(readA, readB):
			return false
		}
	}
	return true
}

// decodeNumbers reads a JSON value into v, keeping its numbers as their text.
func decodeNumbers(value []byte, v *any) error {
	decoder := json.NewDecoder(bytes.NewReader(value))
	decoder.UseNumber()
	return decoder.Decode(v)
}
