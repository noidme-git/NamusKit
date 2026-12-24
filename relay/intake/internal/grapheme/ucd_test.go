package grapheme

import (
	"bufio"
	"bytes"
	"fmt"
	"go/format"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"
	"unicode"
)

// The tables come from four files of the Unicode Character Database: GraphemeBreakProperty.txt and
// GraphemeBreakTest.txt (auxiliary/), emoji-data.txt (emoji/) and DerivedCoreProperties.txt, all of one version, in
// one folder. With RELAY_UCD_DIR naming that folder, TestTablesMatchTheDatabase checks that tables.go holds what the
// files give, and with RELAY_UCD_WRITE=1 it writes tables.go from them first; TestBreakTestCases runs every case of
// GraphemeBreakTest.txt. Without the folder both skip, and the tests in grapheme_test.go check the rules on cases of
// their own.
const (
	databaseFolderVariable = "RELAY_UCD_DIR"
	databaseWriteVariable  = "RELAY_UCD_WRITE"
)

// databaseFolder is the folder RELAY_UCD_DIR names; the test skips without one.
func databaseFolder(t *testing.T) string {
	t.Helper()
	folder := os.Getenv(databaseFolderVariable)
	if folder == "" {
		t.Skipf("set %s to a folder of the Unicode Character Database's files to check the tables", databaseFolderVariable)
	}
	return folder
}

// breakNames are the Grapheme_Cluster_Break values by the names the database gives them.
var breakNames = map[string]property{
	"CR": cr, "LF": lf, "Control": control, "Extend": extend, "ZWJ": zwj, "Regional_Indicator": regionalIndicator,
	"Prepend": prepend, "SpacingMark": spacingMark, "L": hangulL, "V": hangulV, "T": hangulT, "LV": hangulLV,
	"LVT": hangulLVT,
}

// incbNames are the Indic_Conjunct_Break values by the names the database gives them.
var incbNames = map[string]property{"Linker": incbLinker, "Consonant": incbConsonant, "Extend": incbExtend}

// databaseLine is one line of a property file: a run of code points and its fields after them.
type databaseLine struct {
	first, last rune
	fields      []string
}

// readDatabaseFile reads a property file's lines, without comments, and the version its header names.
func readDatabaseFile(t *testing.T, name string) (string, []databaseLine) {
	t.Helper()
	file, err := os.Open(filepath.Join(databaseFolder(t), name))
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	var header []string
	var lines []databaseLine
	scanner := bufio.NewScanner(file)
	for scanner.Scan() {
		line := scanner.Text()
		if len(lines) == 0 && strings.HasPrefix(line, "#") {
			header = append(header, line)
		}
		line, _, _ = strings.Cut(line, "#")
		if strings.TrimSpace(line) == "" {
			continue
		}
		fields := strings.Split(line, ";")
		for index := range fields {
			fields[index] = strings.TrimSpace(fields[index])
		}
		firstText, lastText, isRun := strings.Cut(fields[0], "..")
		if !isRun {
			lastText = firstText
		}
		first, firstErr := strconv.ParseUint(firstText, 16, 32)
		last, lastErr := strconv.ParseUint(lastText, 16, 32)
		if firstErr != nil || lastErr != nil || len(fields) < 2 {
			t.Fatalf("%s: a line that names no code points and value: %q", name, line)
		}
		lines = append(lines, databaseLine{first: rune(first), last: rune(last), fields: fields[1:]})
	}
	if err := scanner.Err(); err != nil {
		t.Fatal(err)
	}
	return fileVersion(name, header), lines
}

// fileVersion is the version a property file's header names: its first line's, "# Name-16.0.0.txt", or for
// emoji-data.txt, whose first line names none, its "Emoji Version 16.0" line's, which gives the first two parts.
func fileVersion(name string, header []string) string {
	if len(header) > 0 {
		if version, isNamed := strings.CutPrefix(header[0], "# "+strings.TrimSuffix(name, ".txt")+"-"); isNamed {
			return strings.TrimSuffix(version, ".txt")
		}
	}
	for _, line := range header {
		if _, after, found := strings.Cut(line, "Emoji Version "); found {
			version, _, _ := strings.Cut(after, " ")
			return version + ".0"
		}
	}
	return ""
}

// run is a run of code points with one property, up to the next run's first: a record of runs (tables.go).
type run struct {
	first rune
	value property
}

// databaseRuns works out the runs from the database's files, and the version they name, which every file must
// share.
func databaseRuns(t *testing.T) (string, []run) {
	t.Helper()
	values := map[rune]property{}
	versions := map[string]bool{}
	version, lines := readDatabaseFile(t, "GraphemeBreakProperty.txt")
	versions[version] = true
	for _, line := range lines {
		value, known := breakNames[line.fields[0]]
		if !known {
			t.Fatalf("GraphemeBreakProperty.txt: a value this package doesn't know: %q", line.fields[0])
		}
		for r := line.first; r <= line.last; r++ {
			if value == hangulLV || value == hangulLVT {
				if r < firstSyllable || r > lastSyllable || propertyOf(r) != value {
					t.Fatalf("GraphemeBreakProperty.txt: U+%04X isn't a syllable as propertyOf works it out", r)
				}
				continue
			}
			values[r] |= value
		}
	}
	version, lines = readDatabaseFile(t, "emoji-data.txt")
	versions[version] = true
	for _, line := range lines {
		if line.fields[0] != "Extended_Pictographic" {
			continue
		}
		for r := line.first; r <= line.last; r++ {
			values[r] |= pictographic
		}
	}
	version, lines = readDatabaseFile(t, "DerivedCoreProperties.txt")
	versions[version] = true
	for _, line := range lines {
		if line.fields[0] != "InCB" {
			continue
		}
		value, known := incbNames[line.fields[1]]
		if !known {
			t.Fatalf("DerivedCoreProperties.txt: an InCB value this package doesn't know: %q", line.fields[1])
		}
		for r := line.first; r <= line.last; r++ {
			values[r] |= value
		}
	}
	if len(versions) != 1 || version == "" {
		t.Fatalf("the files name the versions %v; want one", versions)
	}
	for r := rune(firstSyllable); r <= lastSyllable; r++ {
		if values[r] != 0 {
			t.Fatalf("U+%04X: a syllable with a property beside its own", r)
		}
	}
	var made []run
	for r := rune(0); r <= unicode.MaxRune; r++ {
		if len(made) == 0 || made[len(made)-1].value != values[r] {
			made = append(made, run{first: r, value: values[r]})
		}
	}
	return version, made
}

// runsInUse are the runs tables.go holds, which propertyOf reads.
func runsInUse() []run {
	var held []run
	for index := range len(runs) / runSize {
		held = append(held, run{first: firstOfRun(index), value: property(runs[index*runSize+3])})
	}
	return held
}

// runsPerLine is how many runs a line of tables.go holds.
const runsPerLine = 6

// tablesSource is tables.go as it's written from the runs of a version of the database.
func tablesSource(t *testing.T, version string, made []run) []byte {
	t.Helper()
	var source bytes.Buffer
	source.WriteString("// Code generated by TestTablesMatchTheDatabase (ucd_test.go) from the Unicode Character " +
		"Database; DO NOT EDIT.\n\npackage grapheme\n\n")
	source.WriteString("// unicodeVersion is the version of the Unicode Character Database the runs come from.\n")
	fmt.Fprintf(&source, "const unicodeVersion = %q\n\n", version)
	source.WriteString("// runs are the properties of every code point but the Hangul syllables', as runs of " +
		"code points with one property,\n// in order from U+0000, each up to the next one's first: runSize bytes " +
		"each, the run's first code point in three,\n// big-endian, and then its property.\nconst runs = \"\" +\n")
	for start := 0; start < len(made); start += runsPerLine {
		line := made[start:min(start+runsPerLine, len(made))]
		source.WriteString("\t\"")
		for _, r := range line {
			fmt.Fprintf(&source, `\x%02x\x%02x\x%02x\x%02x`, byte(r.first>>16), byte(r.first>>8), byte(r.first),
				byte(r.value))
		}
		source.WriteString("\"")
		if start+runsPerLine < len(made) {
			source.WriteString(" +")
		}
		fmt.Fprintf(&source, " // from U+%04X\n", line[0].first)
	}
	formatted, err := format.Source(source.Bytes())
	if err != nil {
		t.Fatal(err)
	}
	return formatted
}

func TestTablesMatchTheDatabase(t *testing.T) {
	version, made := databaseRuns(t)
	written := tablesSource(t, version, made)
	if os.Getenv(databaseWriteVariable) == "1" {
		if err := os.WriteFile("tables.go", written, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	committed, err := os.ReadFile("tables.go")
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(committed, written) {
		t.Errorf("tables.go isn't what the database's %s files give: write it again with %s=1", version,
			databaseWriteVariable)
	}
	if version != unicodeVersion || !slices.Equal(made, runsInUse()) {
		t.Errorf("the runs in use aren't the database's %s", version)
	}
}

func TestBreakTestCases(t *testing.T) {
	file, err := os.Open(filepath.Join(databaseFolder(t), "GraphemeBreakTest.txt"))
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	scanner := bufio.NewScanner(file)
	cases := 0
	for line := 1; scanner.Scan(); line++ {
		text, _, _ := strings.Cut(scanner.Text(), "#")
		if strings.TrimSpace(text) == "" {
			continue
		}
		var whole strings.Builder
		var want []string
		for _, field := range strings.Fields(text) {
			switch field {
			case "\u00f7": // a break
				want = append(want, "")
			case "\u00d7": // no break
			default:
				r, err := strconv.ParseUint(field, 16, 32)
				if err != nil {
					t.Fatalf("line %d: %q isn't a code point", line, field)
				}
				whole.WriteRune(rune(r))
				want[len(want)-1] += string(rune(r))
			}
		}
		want = want[:len(want)-1] // the line ends with a break, which starts no cluster
		got := slices.Collect(Clusters(whole.String()))
		if !slices.Equal(got, want) {
			t.Errorf("line %d: %+q; want %+q", line, got, want)
		}
		if Count(whole.String()) != len(want) {
			t.Errorf("line %d: counts %d; want %d", line, Count(whole.String()), len(want))
		}
		cases++
	}
	if err := scanner.Err(); err != nil {
		t.Fatal(err)
	}
	if cases < 1000 {
		t.Errorf("read %d cases; the file holds over a thousand", cases)
	}
}
