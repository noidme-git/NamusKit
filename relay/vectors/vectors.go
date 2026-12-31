// Package vectors is test support: it reads the contract vectors a kit writes, so the relay's packages are tested
// against the very cases the apps' own code makes and reads. The kit writes each area of the contract (geohash cells,
// events, reasons and so on) to relay-vectors/<area>.json, one case a line, and lists every file in
// relay-vectors/MANIFEST.json with its SHA-256, its number of cases and the OS that made them. The kit's writer,
// Tools/relay-vectors/run.sh, makes the files and the manifest; nothing writes them by hand, and nothing here writes
// them at all.
//
// A test calls Load with its area, and Run with its check of each case:
//
//	vectors.Load(t, "geohash").Run(t, func(t *testing.T, c vectors.Case) {
//		var input coverInput
//		var expect coverExpect
//		c.Decode(t, &input, &expect)
//		...
//	})
//
// Load reads strictly. Each line is {"v":1,"name":…,"input":{…},"expect":{…}}, with exactly those keys, none given
// twice at any depth; a case of another version, a file the manifest doesn't name byte for byte, or an area file the
// manifest doesn't list fails the test. An area the kit hasn't written yet skips it, with the writer's name. A test of
// an area the kit has written reads it with Require instead, which fails the test there, so the area can't drop out
// of a run unseen.
//
// An area whose cases check different things, as each input's "operation" or "rule" says, is read a part at a time
// with Where, which names the parts the area's other tests read, so a case of a part no test reads fails the test:
//
//	vectors.Require(t, "geohash").Where(t, "operation", "covering", "encode", "bounds", "neighbors", "chain")
//
// A check that applies to only some cases of a part narrows them with Keep, which fails the test when it keeps none,
// so the test can't pass checking nothing.
//
// A test of every area, such as the layout test that checks each is read by a test of its own, names them with Areas.
//
// Level: organism.
// Test support.
package vectors

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"unicode"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// The places the vectors live, and the kit's tool that writes them.
const (
	// Folder is the folder of vectors at a repository's root.
	Folder = "relay-vectors"
	// Manifest is the file in Folder that lists each area's file.
	Manifest = "MANIFEST.json"
	// Writer is the kit's tool that writes every area's file and the manifest, from the repository's root.
	Writer = "Tools/relay-vectors/run.sh"
)

// version is the one version of the files' format this reader reads, as each case and the manifest give it in "v".
const version = 1

// Area is one area's cases, as its file gives them.
type Area struct {
	// Name is the area, such as "geohash"; its file is Name + ".json".
	Name string
	// OS is the OS the manifest says made the area's vectors, such as "macOS 26.0". Text rules, such as Unicode's
	// folding, can move between OS releases, so a failing case names it.
	OS string
	// Cases are the area's cases, in the file's order, none without its name, input and expect.
	Cases []Case
}

// Case is one vector: what goes in, and what the code that reads it should make of it.
type Case struct {
	// Name names the case, unique in its area.
	Name string
	// Input is what goes in, a JSON object, as the file gives it.
	Input json.RawMessage
	// Expect is what should come out, a JSON object, as the file gives it.
	Expect json.RawMessage
}

// manifest is MANIFEST.json, as the kit's writer gives it.
type manifest struct {
	V     int                      `json:"v"`
	Areas map[string]manifestEntry `json:"areas"`
}

// manifestEntry is one area's file, as the manifest names it: its SHA-256, its number of cases, and the OS that made
// it.
type manifestEntry struct {
	SHA256 string `json:"sha256"`
	Cases  int    `json:"cases"`
	MadeOn string `json:"madeOn"`
}

// line is one case as its line gives it.
type line struct {
	V      int             `json:"v"`
	Name   string          `json:"name"`
	Input  json.RawMessage `json:"input"`
	Expect json.RawMessage `json:"expect"`
}

// Load reads an area's cases from the vectors above the test's folder: the first relay-vectors/MANIFEST.json found
// walking up from it, going no higher than the repository's root, the first folder holding .git.
//
// It skips the test, naming the writer, when the kit hasn't written the area: when there's no manifest that far up,
// or the manifest doesn't list the area and its file isn't there. It fails the test, naming the area, when the area
// isn't a name of lower-case letters, digits and hyphens; when the file and the manifest disagree on its SHA-256 or
// its number of cases, or only one of them has it; when the manifest doesn't name the OS that made it; and when a line
// isn't a case of version 1, read strictly.
func Load(t testing.TB, area string) Area {
	t.Helper()
	return load(t, area, t.Skipf)
}

// Require reads an area's cases as Load does, for a test of an area the kit has written: where Load skips the test
// because the repository's vectors don't hold the area, Require fails it, with the same hint naming the writer, so an
// area that exists can't drop out of a run unseen. Outside any repository, as when the module is read from a module
// cache, there are no vectors to compare with, and it skips the test, as Load does.
func Require(t testing.TB, area string) Area {
	t.Helper()
	return load(t, area, t.Fatalf)
}

// Areas names the areas the manifest lists, sorted, for a test of every area, such as one that checks each is read by
// a test of its own. It finds the manifest as Require does, and fails the test, naming the writer, when the repository
// holds none, or the manifest doesn't read strictly, lists no area or lists a name that isn't an area's. Outside any
// repository, as when the module is read from a module cache, there are no vectors, and it skips the test.
func Areas(t testing.TB) []string {
	t.Helper()
	_, listed, found := readAbove(t, "the manifest's areas", t.Fatalf)
	if !found {
		return nil
	}
	if len(listed.Areas) == 0 {
		t.Fatalf("vectors: %s lists no area; write it again with %s", Manifest, Writer)
		return nil
	}
	areas := slices.Sorted(maps.Keys(listed.Areas))
	for _, area := range areas {
		if !isAreaName(area) {
			t.Fatalf("vectors: %s lists %q, which isn't an area's name: lower-case letters and digits, joined by "+
				"hyphens; write it again with %s", Manifest, area, Writer)
			return nil
		}
	}
	return areas
}

// load reads an area's cases, as Load and Require do, ending the test with missing when its repository's vectors don't
// hold the area.
func load(t testing.TB, area string, missing func(format string, args ...any)) Area {
	t.Helper()
	if !isAreaName(area) {
		t.Fatalf("vectors: %q isn't an area's name: lower-case letters and digits, joined by hyphens", area)
		return Area{}
	}
	folder, listed, found := readAbove(t, fmt.Sprintf("area %q", area), missing)
	if !found {
		return Area{}
	}
	data, err := os.ReadFile(filepath.Join(folder, area+".json"))
	entry, isListed := listed.Areas[area]
	switch {
	case err != nil && !errors.Is(err, fs.ErrNotExist):
		t.Fatalf("vectors: area %q: %v", area, err)
		return Area{}
	case err != nil && !isListed:
		missing("vectors: area %q isn't there: the kit hasn't written it; its writer, %s, writes the area's file and "+
			"its line in %s", area, Writer, Manifest)
		return Area{}
	case err != nil:
		t.Fatalf("vectors: area %q: %s lists %s.json, which isn't there; write both again with %s", area, Manifest,
			area, Writer)
		return Area{}
	case !isListed:
		t.Fatalf("vectors: area %q: %s.json is there, but %s doesn't list it; write both again with %s", area, area,
			Manifest, Writer)
		return Area{}
	}
	if entry.MadeOn == "" {
		t.Fatalf("vectors: area %q: %s doesn't name the OS that made it; write both again with %s", area, Manifest,
			Writer)
		return Area{}
	}
	cases, err := readCases(data, entry)
	if err != nil {
		t.Fatalf("vectors: area %q (made on %s): %v", area, entry.MadeOn, err)
		return Area{}
	}
	return Area{Name: area, OS: entry.MadeOn, Cases: cases}
}

// Run runs check on each case, as a subtest named by the case. When a case fails, it says so with the area and the
// OS that made the vectors, so a disagreement an OS's own text rules made can be told from one in the code.
func (a Area) Run(t *testing.T, check func(t *testing.T, c Case)) {
	t.Helper()
	for _, c := range a.Cases {
		t.Run(c.Name, func(t *testing.T) {
			t.Cleanup(func() {
				if t.Failed() {
					t.Logf("vectors: case %q of area %q, made on %s, failed", c.Name, a.Name, a.OS)
				}
			})
			check(t, c)
		})
	}
}

// Where are the area's cases whose input gives key the text value: the "covering" cases of the geohash area, say,
// whose input's "operation" says what each case checks. The area's other cases are other tests' to read, and others
// names the values they read: a case whose input gives key none of value and others, or gives it as no text, fails
// t, naming the case, so a case no test reads can't pass unseen; and so does an area with no case of value. It keeps
// the cases' order, the area's name and its OS.
func (a Area) Where(t testing.TB, key, value string, others ...string) Area {
	t.Helper()
	values := append([]string{value}, others...)
	var found []Case
	for _, c := range a.Cases {
		var fields map[string]json.RawMessage
		var given *string
		if json.Unmarshal(c.Input, &fields) != nil || json.Unmarshal(fields[key], &given) != nil || given == nil {
			t.Fatalf("vectors: case %q of area %q: its input gives %q as no text", c.Name, a.Name, key)
			return Area{}
		}
		if !slices.Contains(values, *given) {
			t.Fatalf("vectors: case %q of area %q: its input's %q, %q, is none of %q, so no test reads it", c.Name,
				a.Name, key, *given, values)
			return Area{}
		}
		if *given == value {
			found = append(found, c)
		}
	}
	if len(found) == 0 {
		t.Fatalf("vectors: area %q has no case whose input's %q is %q", a.Name, key, value)
		return Area{}
	}
	return Area{Name: a.Name, OS: a.OS, Cases: found}
}

// Keep are the area's cases keep reports true for: those a test's check applies to, when it applies to only some
// cases of a part, such as the coverings that make cells; the others are another test's to check. what names the
// cases it keeps, and an area with none of them fails t, naming it, so a test can't pass checking nothing. It keeps
// the cases' order, the area's name and its OS.
func (a Area) Keep(t testing.TB, what string, keep func(Case) bool) Area {
	t.Helper()
	var kept []Case
	for _, c := range a.Cases {
		if keep(c) {
			kept = append(kept, c)
		}
	}
	if len(kept) == 0 {
		t.Fatalf("vectors: area %q has no %s", a.Name, what)
		return Area{}
	}
	return Area{Name: a.Name, OS: a.OS, Cases: kept}
}

// Decode reads the case's input and expect into the test's own types, strictly, as Load reads the case: every key a
// field of the type, none given twice. It fails the test, naming the case, on either one it can't read.
func (c Case) Decode(t testing.TB, input, expect any) {
	t.Helper()
	if err := strict.Decode(c.Input, input); err != nil {
		t.Fatalf("vectors: case %q: its input: %v", c.Name, err)
		return
	}
	if err := strict.Decode(c.Expect, expect); err != nil {
		t.Fatalf("vectors: case %q: its expect: %v", c.Name, err)
	}
}

// readAbove finds the vectors above the test's folder, as findFolder does, and reads their manifest, for a test of
// what, such as an area. It skips the test outside any repository, ends it with missing when its repository holds no
// manifest, and fails it when the manifest doesn't read; and it reports false when it has ended the test.
func readAbove(t testing.TB, what string, missing func(format string, args ...any)) (string, manifest, bool) {
	t.Helper()
	folder, inRepository, err := findFolder()
	switch {
	case err != nil:
		t.Fatalf("vectors: %s: %v", what, err)
		return "", manifest{}, false
	case folder == "" && !inRepository:
		t.Skipf("vectors: %s skipped: this test's folder is in no repository, so there are no %s to read; the kit "+
			"writes them with %s", what, Folder, Writer)
		return "", manifest{}, false
	case folder == "":
		missing("vectors: %s isn't there: there's no %s/%s above this test's folder in its repository; the kit writes "+
			"them with %s", what, Folder, Manifest, Writer)
		return "", manifest{}, false
	}
	listed, err := readManifest(folder)
	if err != nil {
		t.Fatalf("vectors: %s: %v", what, err)
		return "", manifest{}, false
	}
	return folder, listed, true
}

// findFolder walks up from the working folder, where a test runs, to the first holding relay-vectors/MANIFEST.json,
// stopping after the repository's root, the first folder holding .git. It gives the vectors' folder; or, when it finds
// none, "" and whether it stopped at a repository's root rather than the file system's.
func findFolder() (string, bool, error) {
	dir, err := os.Getwd()
	if err != nil {
		return "", false, err
	}
	for {
		folder := filepath.Join(dir, Folder)
		if _, err := os.Stat(filepath.Join(folder, Manifest)); err == nil {
			return folder, false, nil
		} else if !errors.Is(err, fs.ErrNotExist) {
			return "", false, err
		}
		if _, err := os.Stat(filepath.Join(dir, ".git")); err == nil {
			return "", true, nil
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			return "", false, nil
		}
		dir = parent
	}
}

// readManifest reads the manifest in the vectors' folder, strictly.
func readManifest(folder string) (manifest, error) {
	data, err := os.ReadFile(filepath.Join(folder, Manifest))
	if err != nil {
		return manifest{}, err
	}
	var listed manifest
	if err := strict.DecodeFile(data, &listed); err != nil {
		return manifest{}, fmt.Errorf("%s: %w", Manifest, err)
	}
	if listed.V != version {
		return manifest{}, fmt.Errorf("%s has \"v\" %d; this reader reads \"v\" %d", Manifest, listed.V, version)
	}
	return listed, nil
}

// readCases checks an area's file against its manifest entry, then reads its cases: one a line, each line ending
// with a newline.
func readCases(data []byte, entry manifestEntry) ([]Case, error) {
	sum := sha256.Sum256(data)
	if hex.EncodeToString(sum[:]) != entry.SHA256 {
		return nil, fmt.Errorf("the file isn't the one %s names: their SHA-256s differ; write both again with %s, "+
			"never by hand", Manifest, Writer)
	}
	if len(data) > 0 && data[len(data)-1] != '\n' {
		return nil, errors.New("the file doesn't end with a newline")
	}
	lines := bytes.Split(data, []byte("\n"))
	lines = lines[:len(lines)-1]
	if len(lines) != entry.Cases {
		return nil, fmt.Errorf("%s says %d cases, the file has %d lines", Manifest, entry.Cases, len(lines))
	}
	if len(lines) == 0 {
		return nil, errors.New("the area has no cases")
	}
	cases := make([]Case, 0, len(lines))
	for index, text := range lines {
		c, err := readCase(text)
		if err != nil {
			return nil, fmt.Errorf("line %d: %w", index+1, err)
		}
		if slices.ContainsFunc(cases, func(other Case) bool { return other.Name == c.Name }) {
			return nil, fmt.Errorf("line %d: case %q: the name is given twice", index+1, c.Name)
		}
		cases = append(cases, c)
	}
	return cases, nil
}

// readCase reads one line as a case, strictly.
func readCase(text []byte) (Case, error) {
	if len(text) == 0 {
		return Case{}, errors.New("an empty line")
	}
	var read line
	if err := strict.DecodeFile(text, &read); err != nil {
		return Case{}, err
	}
	if read.Name == "" || !utf8.ValidString(read.Name) || strings.ContainsFunc(read.Name, unicode.IsControl) {
		return Case{}, errors.New("a case needs a name of printable text")
	}
	if read.V != version {
		return Case{}, fmt.Errorf("case %q has \"v\" %d; this reader reads \"v\" %d", read.Name, read.V, version)
	}
	if !isObject(read.Input) {
		return Case{}, fmt.Errorf("case %q: its input isn't a JSON object", read.Name)
	}
	if !isObject(read.Expect) {
		return Case{}, fmt.Errorf("case %q: its expect isn't a JSON object", read.Name)
	}
	return Case{Name: read.Name, Input: read.Input, Expect: read.Expect}, nil
}

// isObject reports whether a JSON value, already read whole, is an object.
func isObject(value json.RawMessage) bool {
	return len(value) > 0 && value[0] == '{'
}

// isAreaName reports whether text names an area: lower-case ASCII letters and digits, joined by single hyphens, so
// it names a file in the folder and nothing outside it.
func isAreaName(text string) bool {
	if text == "" || len(text) > 64 || text[0] == '-' || text[len(text)-1] == '-' || strings.Contains(text, "--") {
		return false
	}
	return !strings.ContainsFunc(text, func(r rune) bool {
		return (r < 'a' || r > 'z') && (r < '0' || r > '9') && r != '-'
	})
}
