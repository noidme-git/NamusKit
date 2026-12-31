package vectors_test

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// The OS the sample manifests say made their vectors.
const madeOn = "macOS 26.0"

// The sample area's two cases, one JSON line each, as the kit's writer gives them.
const sampleLines = `{"expect":{"cells":["tdr1"]},"input":{"cell":"tdr1w"},"name":"one cell","v":1}` + "\n" +
	`{"expect":{"cells":[]},"input":{"cell":"zz"},"name":"another cell","v":1}` + "\n"

// digest is a file's SHA-256 as the manifest gives it.
func digest(contents string) string {
	sum := sha256.Sum256([]byte(contents))
	return hex.EncodeToString(sum[:])
}

// manifest is a MANIFEST.json naming one area's file by its SHA-256, its case count and the OS that made it, as the
// kit's writer gives it.
func manifest(area, contents string, cases int) string {
	return fmt.Sprintf(`{"areas":{%q:{"cases":%d,"madeOn":%q,"sha256":%q}},"v":1}`, area, cases, madeOn,
		digest(contents))
}

// sampleTree is a repository holding the sample area, with a test's folder two levels down.
func sampleTree(lines string) map[string]string {
	return map[string]string{
		".git":                        "gitdir: elsewhere\n",
		"relay-vectors/MANIFEST.json": manifest("sample", sampleLines, 2),
		"relay-vectors/sample.json":   lines,
		"relay/pkg/doc.go":            "package pkg\n",
	}
}

// outcome is how Load ended for a fake test: what it gave, or why it skipped or failed.
type outcome struct {
	area    vectors.Area
	skipped string
	failed  string
}

// fakeTest stands for a test, so a test here can see Load skip or fail one. Load may call only these methods.
type fakeTest struct {
	testing.TB
	result *outcome
}

func (f fakeTest) Helper() {}

func (f fakeTest) Skipf(format string, args ...any) {
	f.result.skipped = fmt.Sprintf(format, args...)
	runtime.Goexit()
}

func (f fakeTest) Fatalf(format string, args ...any) {
	f.result.failed = fmt.Sprintf(format, args...)
	runtime.Goexit()
}

// reader is a way to read an area: Load or Require.
type reader struct {
	name string
	read func(t testing.TB, area string) vectors.Area
}

// readers gives Load and Require.
func readers() []reader {
	return []reader{{"Load", vectors.Load}, {"Require", vectors.Require}}
}

// load runs Load for a fake test whose folder is dir, inside a tree of files, and says how it ended.
func load(t *testing.T, files map[string]string, dir, area string) outcome {
	t.Helper()
	return readIn(t, vectors.Load, files, dir, area)
}

// readIn runs read for a fake test whose folder is dir, inside a tree of files, and says how it ended.
func readIn(t *testing.T, read func(testing.TB, string) vectors.Area, files map[string]string, dir,
	area string) outcome {
	t.Helper()
	root := testkit.TempDir(t, files)
	t.Chdir(filepath.Join(root, filepath.FromSlash(dir)))
	var result outcome
	done := make(chan struct{})
	go func() {
		defer close(done)
		result.area = read(fakeTest{result: &result}, area)
	}()
	<-done
	return result
}

// Load and Require give an area's cases, in the file's order, with the OS the manifest says made them, from a folder
// found by walking up from the test's own.
func TestLoadReadsAnArea(t *testing.T) {
	for _, reader := range readers() {
		t.Run(reader.name, func(t *testing.T) {
			got := readIn(t, reader.read, sampleTree(sampleLines), "relay/pkg", "sample")
			if got.skipped != "" || got.failed != "" {
				t.Fatalf("%s skipped %q, failed %q", reader.name, got.skipped, got.failed)
			}
			area := got.area
			if area.Name != "sample" || area.OS != madeOn || len(area.Cases) != 2 {
				t.Fatalf("%s gave %q made on %q with %d cases", reader.name, area.Name, area.OS, len(area.Cases))
			}
			first, second := area.Cases[0], area.Cases[1]
			if first.Name != "one cell" || string(first.Input) != `{"cell":"tdr1w"}` ||
				string(first.Expect) != `{"cells":["tdr1"]}` || second.Name != "another cell" {
				t.Errorf("%s gave the cases %+v and %+v", reader.name, first, second)
			}
		})
	}
}

// Load fails a test, naming the area, when the area's file isn't the one the manifest names, or a line isn't a case
// as the format gives it, read strictly.
func TestLoadRefuses(t *testing.T) {
	withManifest := func(lines string, cases int) map[string]string {
		files := sampleTree(lines)
		files["relay-vectors/MANIFEST.json"] = manifest("sample", lines, cases)
		return files
	}
	changed := sampleTree(strings.Replace(sampleLines, "tdr1w", "tdr1x", 1))
	unlisted := sampleTree(sampleLines)
	unlisted["relay-vectors/other.json"] = sampleLines
	unlisted["relay-vectors/MANIFEST.json"] = manifest("other", sampleLines, 2)
	listedOnly := sampleTree(sampleLines)
	delete(listedOnly, "relay-vectors/sample.json")
	badManifest := func(text string) map[string]string {
		files := sampleTree(sampleLines)
		files["relay-vectors/MANIFEST.json"] = text
		return files
	}
	oneCase := func(line string) map[string]string { return withManifest(line+"\n", 1) }
	tests := []struct {
		name  string
		files map[string]string
		area  string
		want  []string
	}{
		{"a changed byte", changed, "sample", []string{`"sample"`, "SHA-256", "Tools/relay-vectors/run.sh"}},
		{"another count", withManifest(sampleLines, 3), "sample", []string{`"sample"`, "3 cases", "2"}},
		{"a file the manifest doesn't list", unlisted, "sample", []string{`"sample"`, "MANIFEST.json"}},
		{"a listed file that isn't there", listedOnly, "sample", []string{`"sample"`, "sample.json"}},
		{"a version other than 1", oneCase(`{"expect":{},"input":{},"name":"later","v":2}`), "sample",
			[]string{`"sample"`, `"later"`, `"v" 2`}},
		{"an unknown key", oneCase(`{"expect":{},"input":{},"name":"extra","note":"x","v":1}`), "sample",
			[]string{`"sample"`, "line 1", "unknown key"}},
		{"a key in another case", oneCase(`{"Expect":{},"input":{},"name":"upper","v":1}`), "sample",
			[]string{`"sample"`, "line 1", "key in another case"}},
		{"a key given twice", oneCase(`{"expect":{},"input":{"a":1,"a":2},"name":"twice","v":1}`), "sample",
			[]string{`"sample"`, "line 1", "key given twice"}},
		{"no version", oneCase(`{"expect":{},"input":{},"name":"unversioned"}`), "sample",
			[]string{`"sample"`, "line 1", `no "v"`}},
		{"no name", oneCase(`{"expect":{},"input":{},"v":1}`), "sample", []string{`"sample"`, "line 1", "name"}},
		{"no input", oneCase(`{"expect":{},"name":"inputless","v":1}`), "sample",
			[]string{`"sample"`, `"inputless"`, "input"}},
		{"an expect that isn't an object", oneCase(`{"expect":[],"input":{},"name":"listed","v":1}`), "sample",
			[]string{`"sample"`, `"listed"`, "expect"}},
		{"one name twice", withManifest(`{"expect":{},"input":{},"name":"same","v":1}`+"\n"+
			`{"expect":{},"input":{},"name":"same","v":1}`+"\n", 2), "sample", []string{`"sample"`, `"same"`, "twice"}},
		{"an empty line", withManifest(sampleLines+"\n", 3), "sample", []string{`"sample"`, "line 3"}},
		{"no newline at the end", withManifest(strings.TrimSuffix(sampleLines, "\n"), 2), "sample",
			[]string{`"sample"`, "newline"}},
		{"no cases", withManifest("", 0), "sample", []string{`"sample"`, "no cases"}},
		{"a manifest of another version", badManifest(`{"areas":{},"v":2}`), "sample",
			[]string{"MANIFEST.json", `"v" 2`}},
		{"a manifest with an unknown key", badManifest(`{"areas":{},"os":"x","v":1}`), "sample",
			[]string{"MANIFEST.json", "unknown key"}},
		{"an area without the OS that made it", badManifest(fmt.Sprintf(`{"areas":{"sample":{"cases":2,`+
			`"sha256":%q}},"v":1}`, digest(sampleLines))), "sample", []string{`"sample"`, "MANIFEST.json", "OS"}},
		{"an area that isn't a name", sampleTree(sampleLines), "../sample", []string{`"../sample"`, "area"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := load(t, test.files, "relay/pkg", test.area)
			if got.failed == "" {
				t.Fatalf("Load didn't fail (skipped %q, gave %d cases)", got.skipped, len(got.area.Cases))
			}
			for _, part := range test.want {
				if !strings.Contains(got.failed, part) {
					t.Errorf("the failure %q doesn't say %q", got.failed, part)
				}
			}
		})
	}
}

// areasIn runs Areas for a fake test whose folder is dir, inside a tree of files, and gives the areas it named and how
// it ended.
func areasIn(t *testing.T, files map[string]string, dir string) ([]string, outcome) {
	t.Helper()
	root := testkit.TempDir(t, files)
	t.Chdir(filepath.Join(root, filepath.FromSlash(dir)))
	var areas []string
	var result outcome
	done := make(chan struct{})
	go func() {
		defer close(done)
		areas = vectors.Areas(fakeTest{result: &result})
	}()
	<-done
	return areas, result
}

// Areas names every area the manifest above the test's folder lists, sorted, found as Require finds it.
func TestAreasNamesEachAreaTheManifestLists(t *testing.T) {
	files := sampleTree(sampleLines)
	files["relay-vectors/MANIFEST.json"] = `{"areas":{"sample":{"cases":2,"madeOn":"macOS 26.0","sha256":"` +
		digest(sampleLines) + `"},"fold":{"cases":1,"madeOn":"macOS 26.0","sha256":"` + digest("x") + `"}},"v":1}`
	areas, got := areasIn(t, files, "relay/pkg")
	if got.failed != "" || got.skipped != "" {
		t.Fatalf("Areas failed %q, skipped %q", got.failed, got.skipped)
	}
	if !slices.Equal(areas, []string{"fold", "sample"}) {
		t.Errorf("Areas named %q, want fold and sample", areas)
	}
}

// Areas fails the test, naming the kit's writer, when the repository holds no manifest, when the manifest doesn't
// read, lists no area or lists a name that isn't an area's, so a test of every area can't pass over none; outside any
// repository, as in a module cache, there are no vectors, and it skips the test, as Require does.
func TestAreasRefuses(t *testing.T) {
	withManifest := func(text string) map[string]string {
		files := sampleTree(sampleLines)
		files["relay-vectors/MANIFEST.json"] = text
		return files
	}
	tests := []struct {
		name  string
		files map[string]string
		skips bool
		want  []string
	}{
		{"no vectors in the repository", map[string]string{".git": "x", "relay/pkg/doc.go": "package pkg\n"},
			false, []string{vectors.Manifest, vectors.Writer}},
		{"no repository", map[string]string{"relay/pkg/doc.go": "package pkg\n"}, true, []string{vectors.Writer}},
		{"a manifest of another version", withManifest(`{"areas":{},"v":2}`), false, []string{`"v" 2`}},
		{"a manifest that lists no area", withManifest(`{"areas":{},"v":1}`), false,
			[]string{"no area", vectors.Writer}},
		{"a name that isn't an area's", withManifest(`{"areas":{"../sample":{"cases":2,"madeOn":"macOS 26.0",` +
			`"sha256":"` + digest(sampleLines) + `"}},"v":1}`), false, []string{`"../sample"`, vectors.Writer}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			areas, got := areasIn(t, test.files, "relay/pkg")
			said := got.failed
			if test.skips {
				said = got.skipped
			}
			if said == "" || areas != nil {
				t.Fatalf("Areas named %q, failed %q, skipped %q; want it to skip: %t", areas, got.failed, got.skipped,
					test.skips)
			}
			for _, part := range test.want {
				if !strings.Contains(said, part) {
					t.Errorf("%q doesn't say %q", said, part)
				}
			}
		})
	}
}

// Require reads every area of the repository's own vectors, as the kit's writer made them and Areas names them, so
// the reader and the writer agree on the manifest's format.
func TestLoadReadsTheKitsVectors(t *testing.T) {
	for _, area := range vectors.Areas(t) {
		t.Run(area, func(t *testing.T) {
			got := vectors.Require(t, area)
			if got.Name != area || got.OS == "" || len(got.Cases) == 0 {
				t.Errorf("Load gave %q made on %q with %d cases", got.Name, got.OS, len(got.Cases))
			}
		})
	}
}

// Load skips a test, with a hint naming the kit's writer, when the kit hasn't written its area: when the manifest
// doesn't list it, or there are no vectors above the test's folder in its repository. Require, for an area the kit has
// written, fails the test there instead, with the same hint, so an area that exists never drops out of a run unseen.
// Outside any repository, as in a module cache, there are no vectors to compare with, and both skip.
func TestAMissingArea(t *testing.T) {
	outside := sampleTree(sampleLines)
	delete(outside, ".git")
	outside["repo/.git"] = "gitdir: elsewhere\n"
	outside["repo/relay/pkg/doc.go"] = "package pkg\n"
	tests := []struct {
		name  string
		files map[string]string
		dir   string
		area  string
		// requireSkips is whether Require skips the test too, rather than failing it.
		requireSkips bool
	}{
		{"an area the manifest doesn't list", sampleTree(sampleLines), "relay/pkg", "geohash", false},
		{"no vectors in the repository", map[string]string{".git": "x", "relay/pkg/doc.go": "package pkg\n"},
			"relay/pkg", "geohash", false},
		{"vectors only above the repository", outside, "repo/relay/pkg", "sample", false},
		{"no repository", map[string]string{"relay/pkg/doc.go": "package pkg\n"}, "relay/pkg", "geohash", true},
	}
	for _, test := range tests {
		for _, reader := range readers() {
			t.Run(reader.name+"/"+test.name, func(t *testing.T) {
				got := readIn(t, reader.read, test.files, test.dir, test.area)
				skips := reader.name == "Load" || test.requireSkips
				said := got.failed
				if skips {
					said = got.skipped
				}
				if said == "" {
					t.Fatalf("%s failed %q, skipped %q; want it to skip: %t", reader.name, got.failed, got.skipped,
						skips)
				}
				for _, part := range []string{fmt.Sprintf("%q", test.area), "Tools/relay-vectors/run.sh"} {
					if !strings.Contains(said, part) {
						t.Errorf("%q doesn't say %q", said, part)
					}
				}
			})
		}
	}
}

// Decode reads a case's input and expect strictly, into the test's own types.
func TestDecode(t *testing.T) {
	got := load(t, sampleTree(sampleLines), "relay/pkg", "sample")
	if got.failed != "" || got.skipped != "" {
		t.Fatalf("Load failed %q, skipped %q", got.failed, got.skipped)
	}
	var input struct {
		Cell string `json:"cell"`
	}
	var expect struct {
		Cells []string `json:"cells"`
	}
	got.area.Cases[0].Decode(t, &input, &expect)
	if input.Cell != "tdr1w" || len(expect.Cells) != 1 || expect.Cells[0] != "tdr1" {
		t.Errorf("Decode gave %+v and %+v", input, expect)
	}

	var narrow struct {
		Other string `json:"other"`
	}
	var result outcome
	done := make(chan struct{})
	go func() {
		defer close(done)
		got.area.Cases[0].Decode(fakeTest{result: &result}, &narrow, &expect)
	}()
	<-done
	if !strings.Contains(result.failed, "input") || !strings.Contains(result.failed, "unknown key") {
		t.Errorf("Decode into a type without the input's keys failed with %q", result.failed)
	}
}

// steps is an area of one case for each input, named "case 1", "case 2" and so on in the inputs' order.
func steps(inputs ...string) vectors.Area {
	area := vectors.Area{Name: "steps", OS: madeOn}
	for index, input := range inputs {
		area.Cases = append(area.Cases, vectors.Case{Name: fmt.Sprintf("case %d", index+1),
			Input: json.RawMessage(input), Expect: json.RawMessage(`{}`)})
	}
	return area
}

// where runs Where on an area for a fake test, and says how it ended.
func where(area vectors.Area, key, value string, others ...string) outcome {
	var result outcome
	done := make(chan struct{})
	go func() {
		defer close(done)
		result.area = area.Where(fakeTest{result: &result}, key, value, others...)
	}()
	<-done
	return result
}

// Where gives the cases whose input gives a key one value, in the area's order, with the area's name and OS; the
// area's cases of the other values it's given are other tests' to read.
func TestWhereGivesTheCasesOfAValue(t *testing.T) {
	area := steps(`{"operation":"cover","cell":"u4"}`, `{"operation":"encode"}`, `{"operation":"cover"}`,
		`{"operation":"chain"}`)
	got := where(area, "operation", "cover", "encode", "chain")
	if got.failed != "" || got.skipped != "" {
		t.Fatalf("Where failed %q, skipped %q", got.failed, got.skipped)
	}
	var names []string
	for _, c := range got.area.Cases {
		names = append(names, c.Name)
	}
	if got.area.Name != "steps" || got.area.OS != madeOn || !slices.Equal(names, []string{"case 1", "case 3"}) {
		t.Errorf("Where gave %q made on %q with the cases %q", got.area.Name, got.area.OS, names)
	}
	if string(got.area.Cases[0].Input) != `{"operation":"cover","cell":"u4"}` {
		t.Errorf("Where gave the first case's input as %s", got.area.Cases[0].Input)
	}
}

// Where fails the test, naming the case, on a case whose input gives the key none of the values it's given, or gives
// it as no text, so a case no test reads can't pass unseen; and, naming the area, when no case has the value.
func TestWhereRefuses(t *testing.T) {
	tests := []struct {
		name   string
		area   vectors.Area
		value  string
		others []string
		want   []string
	}{
		{"a value no test reads", steps(`{"operation":"cover"}`, `{"operation":"chain"}`), "cover",
			[]string{"encode"}, []string{`"case 2"`, `"steps"`, `"chain"`, "no test reads it"}},
		{"a value only another area's tests read", steps(`{"operation":"cover"}`, `{"operation":"Cover"}`), "cover",
			nil, []string{`"case 2"`, `"Cover"`}},
		{"no key", steps(`{"operation":"cover"}`, `{"cell":"u4"}`), "cover", nil,
			[]string{`"case 2"`, `"steps"`, `"operation"`}},
		{"a key that isn't text", steps(`{"operation":7}`), "cover", nil, []string{`"case 1"`, `"operation"`}},
		{"a key that's null", steps(`{"operation":null}`), "cover", nil, []string{`"case 1"`, `"operation"`}},
		{"no case of the value", steps(`{"operation":"encode"}`), "cover", []string{"encode"},
			[]string{`"steps"`, `"operation"`, `"cover"`}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := where(test.area, "operation", test.value, test.others...)
			if got.failed == "" {
				t.Fatalf("Where didn't fail (skipped %q, gave %d cases)", got.skipped, len(got.area.Cases))
			}
			for _, part := range test.want {
				if !strings.Contains(got.failed, part) {
					t.Errorf("the failure %q doesn't say %q", got.failed, part)
				}
			}
		})
	}
}

// keep runs Keep on an area for a fake test, and says how it ended.
func keep(area vectors.Area, what string, kept func(vectors.Case) bool) outcome {
	var result outcome
	done := make(chan struct{})
	go func() {
		defer close(done)
		result.area = area.Keep(fakeTest{result: &result}, what, kept)
	}()
	<-done
	return result
}

// hasCells reports whether a case's input gives cells, as a covering past its limit doesn't.
func hasCells(c vectors.Case) bool {
	return !strings.Contains(string(c.Input), `"cells":null`)
}

// Keep gives the cases a test's check applies to, in the area's order, with the area's name and OS; the others are
// another test's to check.
func TestKeepGivesTheCasesACheckAppliesTo(t *testing.T) {
	area := steps(`{"cells":["u4"]}`, `{"cells":null}`, `{"cells":["u5"]}`)
	got := keep(area, "covering that makes cells", hasCells)
	if got.failed != "" || got.skipped != "" {
		t.Fatalf("Keep failed %q, skipped %q", got.failed, got.skipped)
	}
	var names []string
	for _, c := range got.area.Cases {
		names = append(names, c.Name)
	}
	if got.area.Name != "steps" || got.area.OS != madeOn || !slices.Equal(names, []string{"case 1", "case 3"}) {
		t.Errorf("Keep gave %q made on %q with the cases %q", got.area.Name, got.area.OS, names)
	}
}

// Keep fails the test, naming the area and the cases it keeps, when it keeps none, so a test of them can't pass
// checking nothing.
func TestKeepRefusesToKeepNothing(t *testing.T) {
	got := keep(steps(`{"cells":null}`, `{"cells":null}`), "covering that makes cells", hasCells)
	if got.failed == "" {
		t.Fatalf("Keep didn't fail (skipped %q, gave %d cases)", got.skipped, len(got.area.Cases))
	}
	for _, part := range []string{`"steps"`, "covering that makes cells"} {
		if !strings.Contains(got.failed, part) {
			t.Errorf("the failure %q doesn't say %q", got.failed, part)
		}
	}
}

// The environment variable that tells TestHelperRun which folder to run in.
const helperFolder = "VECTORS_HELPER_FOLDER"

// Run runs each case as a subtest named by the case, and a case that fails names the OS that made the vectors, so a
// disagreement made by an OS's own text rules can be told apart. It runs in a copy of this test binary, so the failure
// it shows is the copy's, not this test's.
func TestRunNamesTheCaseAndTheOS(t *testing.T) {
	root := testkit.TempDir(t, sampleTree(sampleLines))
	helper := exec.Command(os.Args[0], "-test.run=^TestHelperRun$", "-test.v")
	helper.Env = append(os.Environ(), helperFolder+"="+filepath.Join(root, "relay", "pkg"))
	output, err := helper.CombinedOutput()
	if err == nil {
		t.Fatalf("the helper's failing case didn't fail it:\n%s", output)
	}
	text := string(output)
	for _, part := range []string{"--- FAIL: TestHelperRun/another_cell", `"another cell"`, `"sample"`, madeOn,
		"--- PASS: TestHelperRun/one_cell"} {
		if !strings.Contains(text, part) {
			t.Errorf("the helper's output doesn't say %q:\n%s", part, text)
		}
	}
	if strings.Count(text, madeOn) != 1 {
		t.Errorf("the OS is named %d times, want once, for the one failing case:\n%s", strings.Count(text, madeOn), text)
	}
}

// TestHelperRun is TestRunNamesTheCaseAndTheOS's copy: it runs only in the binary that test starts, and fails one
// of the sample's cases there.
func TestHelperRun(t *testing.T) {
	folder := os.Getenv(helperFolder)
	if folder == "" {
		return
	}
	t.Chdir(folder)
	vectors.Load(t, "sample").Run(t, func(t *testing.T, c vectors.Case) {
		if c.Name == "another cell" {
			t.Errorf("the code under test disagrees")
		}
	})
}
