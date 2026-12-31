package render_test

import (
	"bytes"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/render"
)

// updateGolden names the environment variable that, set to "update", has the golden tests write what the render
// gives in place of their golden files, for a person to read line by line before they're committed.
const updateGolden = "RELAY_RENDER_GOLDEN"

// readFile reads a file the tests use, from this package's folder.
func readFile(t *testing.T, name string) []byte {
	t.Helper()
	data, err := os.ReadFile(filepath.FromSlash(name))
	if err != nil {
		t.Fatalf("ReadFile: %v", err)
	}
	return data
}

// sampleFolder is the kit's sample instance's folder as an operator keeps it: the sample instance's file, and the two
// profiles the render reads, the private-mailbox template as its policy and a gate profile of the tests' own, whose
// numbers differ from strfry's own defaults so a test can tell which gave a value.
func sampleFolder(t *testing.T) fstest.MapFS {
	t.Helper()
	return fstest.MapFS{
		"sample.json":          {Data: readFile(t, "../templates/instance/sample.json")},
		"profiles/policy.json": {Data: readFile(t, "../templates/policy/private-mailbox.json")},
		"profiles/gate.json":   {Data: readFile(t, "testdata/sample/gate.json")},
	}
}

// parsed reads the instance file in folder, a folder FuzzRender's seeds hold too.
func parsed(t *testing.T, folder fstest.MapFS, file string) instance.Instance {
	t.Helper()
	hookFolder(t, folder, file)
	in, err := instance.Parse(folder[file].Data)
	if err != nil {
		t.Fatalf("instance.Parse: %v", err)
	}
	return in
}

// renderSample renders the kit's sample instance, by path.
func renderSample(t *testing.T) map[string]render.File {
	t.Helper()
	folder := sampleFolder(t)
	return rendered(t, parsed(t, folder, "sample.json"), folder)
}

// rendered renders in from folder, by path, and fails the test when the render refuses it.
func rendered(t *testing.T, in instance.Instance, folder fs.FS) map[string]render.File {
	t.Helper()
	files, err := render.Render(in, folder)
	if err != nil {
		t.Fatalf("Render: %v", err)
	}
	byPath := make(map[string]render.File, len(files))
	for _, file := range files {
		if _, isTwice := byPath[file.Path]; isTwice {
			t.Fatalf("Render gave %s twice", file.Path)
		}
		byPath[file.Path] = file
	}
	return byPath
}

// checkGolden compares the file the render gives at path with its golden file, testdata/golden/sample/<path>, byte
// for byte; with RELAY_RENDER_GOLDEN=update, it writes the golden file instead.
func checkGolden(t *testing.T, files map[string]render.File, path string) {
	t.Helper()
	file, isGiven := files[path]
	if !isGiven {
		t.Fatalf("Render gave no %s; it gave %v", path, paths(files))
	}
	golden := filepath.Join("testdata", "golden", "sample", filepath.FromSlash(path))
	if os.Getenv(updateGolden) == "update" {
		if err := os.MkdirAll(filepath.Dir(golden), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(golden, file.Data, 0o644); err != nil {
			t.Fatal(err)
		}
		return
	}
	want := readFile(t, filepath.ToSlash(golden))
	if !bytes.Equal(file.Data, want) {
		line, gotLine, wantLine := firstDifference(file.Data, want)
		t.Errorf("%s differs from its golden file at line %d:\n got: %q\nwant: %q", path, line, gotLine, wantLine)
	}
}

// firstDifference gives the first line, counted from 1, at which got and want differ, and each one's text there.
func firstDifference(got, want []byte) (line int, gotLine, wantLine string) {
	gotLines, wantLines := strings.Split(string(got), "\n"), strings.Split(string(want), "\n")
	for index := range max(len(gotLines), len(wantLines)) {
		g, w := lineAt(gotLines, index), lineAt(wantLines, index)
		if g != w {
			return index + 1, g, w
		}
	}
	return 0, "", ""
}

// lineAt is lines[index], or "" past its end.
func lineAt(lines []string, index int) string {
	if index < len(lines) {
		return lines[index]
	}
	return ""
}

// paths lists the paths files has, sorted.
func paths(files map[string]render.File) []string {
	list := make([]string, 0, len(files))
	for path := range files {
		list = append(list, path)
	}
	slices.Sort(list)
	return list
}

// hasLine reports whether text has line as one of its lines, its spaces at either end aside.
func hasLine(text, line string) bool {
	return slices.ContainsFunc(strings.Split(text, "\n"), func(each string) bool {
		return strings.TrimSpace(each) == line
	})
}
