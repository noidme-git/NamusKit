package render_test

import (
	"io/fs"
	"math/rand/v2"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/render"
)

// file is a file a render gives, or one a folder holds: at path, with mode and data.
func file(path string, mode fs.FileMode, data string) render.File {
	return render.File{Path: path, Mode: mode, Data: []byte(data)}
}

// numbered is the lines from 1 to n, each its number, with lines changed to their words.
func numbered(n int, changed map[int]string) string {
	var out strings.Builder
	for line := 1; line <= n; line++ {
		text, isChanged := changed[line]
		if !isChanged {
			text = strconv.Itoa(line)
		}
		out.WriteString(text + "\n")
	}
	return out.String()
}

func TestDiff(t *testing.T) {
	const ten = "one\ntwo\nthree\nfour\nfive\nsix\nseven\neight\nnine\nten\n"
	// The hunks below are those diff -u gives for the same files.
	tests := []struct {
		name          string
		before, after []render.File
		want          string
	}{
		{name: "the same files", before: []render.File{file("host/a.conf", 0o644, ten)},
			after: []render.File{file("host/a.conf", 0o644, ten)}, want: ""},
		{name: "no files", want: ""},
		{name: "a line changed, within three lines of context",
			before: []render.File{file("host/a.conf", 0o644, ten)},
			after:  []render.File{file("host/a.conf", 0o644, strings.Replace(ten, "five", "FIVE", 1))},
			want: "diff a/host/a.conf b/host/a.conf\n--- a/host/a.conf\n+++ b/host/a.conf\n" +
				"@@ -2,7 +2,7 @@\n two\n three\n four\n-five\n+FIVE\n six\n seven\n eight\n"},
		{name: "two changes six lines apart: one hunk",
			before: []render.File{file("f", 0o644, numbered(20, nil))},
			after:  []render.File{file("f", 0o644, numbered(20, map[int]string{5: "five", 11: "eleven"}))},
			want: "diff a/f b/f\n--- a/f\n+++ b/f\n@@ -2,13 +2,13 @@\n 2\n 3\n 4\n-5\n+five\n 6\n 7\n 8\n 9\n 10\n" +
				"-11\n+eleven\n 12\n 13\n 14\n"},
		{name: "two changes seven lines apart: a hunk each",
			before: []render.File{file("f", 0o644, numbered(20, nil))},
			after:  []render.File{file("f", 0o644, numbered(20, map[int]string{5: "five", 13: "thirteen"}))},
			want: "diff a/f b/f\n--- a/f\n+++ b/f\n@@ -2,7 +2,7 @@\n 2\n 3\n 4\n-5\n+five\n 6\n 7\n 8\n" +
				"@@ -10,7 +10,7 @@\n 10\n 11\n 12\n-13\n+thirteen\n 14\n 15\n 16\n"},
		{name: "changes at either end of a file",
			before: []render.File{file("f", 0o644, numbered(20, nil))},
			after:  []render.File{file("f", 0o644, numbered(20, map[int]string{2: "two", 18: "eighteen"}))},
			want: "diff a/f b/f\n--- a/f\n+++ b/f\n@@ -1,5 +1,5 @@\n 1\n-2\n+two\n 3\n 4\n 5\n" +
				"@@ -15,6 +15,6 @@\n 15\n 16\n 17\n-18\n+eighteen\n 19\n 20\n"},
		{name: "lines added and removed",
			before: []render.File{file("f", 0o644, "a\nb\nc\nd\n")},
			after:  []render.File{file("f", 0o644, "a\nc\nx\ny\nd\n")},
			want:   "diff a/f b/f\n--- a/f\n+++ b/f\n@@ -1,4 +1,5 @@\n a\n-b\n c\n+x\n+y\n d\n"},
		{name: "a file only the render gives, with its mode",
			after: []render.File{file("host/opt/run", 0o755, "#!/bin/sh\nexec true\n")},
			want: "diff a/host/opt/run b/host/opt/run\nnew file mode 0755\n--- /dev/null\n+++ b/host/opt/run\n" +
				"@@ -0,0 +1,2 @@\n+#!/bin/sh\n+exec true\n"},
		{name: "a file only the folder holds: its mode, and nothing of what it holds, which isn't the render's",
			before: []render.File{file("host/etc/relay/secrets/key", 0o600, "a secret\n")},
			want:   "diff a/host/etc/relay/secrets/key b/host/etc/relay/secrets/key\ndeleted file mode 0600\n"},
		{name: "an empty file only the render gives", after: []render.File{file("e", 0o644, "")},
			want: "diff a/e b/e\nnew file mode 0644\n"},
		{name: "a mode alone", before: []render.File{file("run", 0o644, "x\n")},
			after: []render.File{file("run", 0o755, "x\n")}, want: "diff a/run b/run\nold mode 0644\nnew mode 0755\n"},
		{name: "a mode and a line", before: []render.File{file("run", 0o600, "x\n")},
			after: []render.File{file("run", 0o644, "y\n")},
			want:  "diff a/run b/run\nold mode 0600\nnew mode 0644\n--- a/run\n+++ b/run\n@@ -1 +1 @@\n-x\n+y\n"},
		{name: "a last line with no line break",
			before: []render.File{file("f", 0o644, "a\nb")}, after: []render.File{file("f", 0o644, "a\nb\n")},
			want: "diff a/f b/f\n--- a/f\n+++ b/f\n@@ -1,2 +1,2 @@\n a\n-b\n\\ No newline at end of file\n+b\n"},
		{name: "a file that isn't text", before: []render.File{file("f", 0o644, "a\x00b\n")},
			after: []render.File{file("f", 0o644, "ab\n")}, want: "diff a/f b/f\nBinary files a/f and b/f differ\n"},
		{name: "a file that isn't UTF-8, only the render gives", after: []render.File{file("f", 0o644, "\xff\n")},
			want: "diff a/f b/f\nnew file mode 0644\nBinary files /dev/null and b/f differ\n"},
		{name: "files by path, whatever order they come in",
			before: []render.File{file("b", 0o644, "1\n"), file("a", 0o644, "1\n")},
			after:  []render.File{file("a", 0o644, "2\n"), file("b", 0o644, "2\n")},
			want: "diff a/a b/a\n--- a/a\n+++ b/a\n@@ -1 +1 @@\n-1\n+2\n" +
				"diff a/b b/b\n--- a/b\n+++ b/b\n@@ -1 +1 @@\n-1\n+2\n"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := string(render.Diff(test.before, test.after)); got != test.want {
				t.Errorf("Diff gave\n%s\nwant\n%s", got, test.want)
			}
		})
	}
}

func TestDiffOfTheSampleWithItselfIsEmpty(t *testing.T) {
	folder := sampleFolder(t)
	in := parsed(t, folder, "sample.json")
	if got := render.Diff(renderFiles(t, in, folder), renderFiles(t, in, folder)); len(got) != 0 {
		t.Errorf("Diff of two renders of the sample:\n%s", got)
	}
}

func TestDiffsHunksMakeTheFileBeforeTheFileAfter(t *testing.T) {
	// Files of a few lines drawn from a few words, so lines repeat, as a configuration's braces and blank lines do:
	// each diff's hunks, applied as patch applies them, make the file before into the file after.
	random := rand.New(rand.NewPCG(3, 25)) // seeded, so every run checks the same files
	for range 3000 {
		before, after := randomLines(random), randomLines(random)
		diff := render.Diff([]render.File{file("f", 0o644, strings.Join(before, ""))},
			[]render.File{file("f", 0o644, strings.Join(after, ""))})
		if got := applied(t, before, string(diff)); !slices.Equal(got, after) {
			t.Fatalf("the hunks of\n%s\nmake %q of %q, want %q", diff, got, before, after)
		}
	}
}

// randomLines is up to a dozen lines, each one of six words.
func randomLines(random *rand.Rand) []string {
	lines := make([]string, random.IntN(13))
	for index := range lines {
		lines[index] = string(rune('a'+random.IntN(6))) + "\n"
	}
	return lines
}

// hunkHeader is a hunk's header: where its lines start in the file before and after, and how many each has, one
// when left out.
var hunkHeader = regexp.MustCompile(`^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@\n$`)

// applied is before with the hunks of one file's diff applied, as patch applies them. It fails the test when a
// hunk's numbers don't count its lines, or its context and removed lines aren't before's at its place.
func applied(t *testing.T, before []string, diff string) []string {
	t.Helper()
	var after []string
	at, hunk := 0, []int(nil) // the lines of before taken; the current hunk's lines left, before and after
	for _, line := range strings.SplitAfter(diff, "\n") {
		if found := hunkHeader.FindStringSubmatch(line); found != nil {
			if hunk != nil && (hunk[0] != 0 || hunk[1] != 0) {
				t.Fatalf("a hunk ends with lines it counts still to come, in\n%s", diff)
			}
			from, count, to, toCount := number(found[1]), countOf(found[2]), number(found[3]), countOf(found[4])
			start := from - 1
			if count == 0 {
				start = from
			}
			after = append(after, before[at:start]...)
			at, hunk = start, []int{count, toCount}
			if place := to - min(toCount, 1); place != len(after) {
				t.Fatalf("a hunk starts at line %d after, want %d, in\n%s", to, len(after)+1, diff)
			}
			continue
		}
		if hunk == nil || line == "" {
			continue // the file's header lines
		}
		mark, text := line[0], line[1:]
		if mark != '+' && (at >= len(before) || before[at] != text) {
			t.Fatalf("line %d before is %q, want %q, in\n%s", at+1, lineOr(before, at), text, diff)
		}
		switch mark {
		case ' ':
			after, at, hunk[0], hunk[1] = append(after, text), at+1, hunk[0]-1, hunk[1]-1
		case '-':
			at, hunk[0] = at+1, hunk[0]-1
		case '+':
			after, hunk[1] = append(after, text), hunk[1]-1
		default:
			t.Fatalf("a hunk's line %q, in\n%s", line, diff)
		}
	}
	if hunk != nil && (hunk[0] != 0 || hunk[1] != 0) {
		t.Fatalf("the last hunk's lines don't make the counts its header gives, in\n%s", diff)
	}
	return append(after, before[at:]...)
}

// number is digits as a number.
func number(digits string) int {
	n, err := strconv.Atoi(digits)
	if err != nil {
		panic(err)
	}
	return n
}

// countOf is a hunk's count of lines: one when its header leaves it out.
func countOf(digits string) int {
	if digits == "" {
		return 1
	}
	return number(digits)
}

// lineOr is lines[at], or "" past their end.
func lineOr(lines []string, at int) string {
	if at < len(lines) {
		return lines[at]
	}
	return ""
}
