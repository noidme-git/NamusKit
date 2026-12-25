package render

import (
	"bytes"
	"cmp"
	"fmt"
	"maps"
	"slices"
	"strconv"
	"unicode/utf8"
)

// Diff gives how the files after differ from the files before, as a unified diff for a person to read, or nothing
// when they're the same: before are the files as they are, such as those a host runs or an earlier render, and after
// are a render's, each by its path under the folder it's written to, once. It gives each path either holds that
// differs, by path:
//
//   - a line "diff a/<path> b/<path>";
//   - the permissions, in octal, of a file only after holds ("new file mode 0644") or only before holds ("deleted
//     file mode 0644"), or of both where they differ ("old mode 0644", then "new mode 0755");
//   - and how the contents of a file after holds differ, as diff -u gives it, with three lines of context: under
//     "--- a/<path>" and "+++ b/<path>", "/dev/null" naming before when the file is new; or "Binary files a/<path>
//     and b/<path> differ" when one side isn't text, UTF-8 with no NUL.
//
// It shows nothing of what a file only before holds: that file isn't the render's, and may be any file gathered with
// a host's, such as a secret, while its path and mode say all a dry run needs, that the render doesn't write it. It
// compares a file's permissions and contents, not its type or times.
func Diff(before, after []File) []byte {
	was, is := byPath(before), byPath(after)
	paths := maps.Clone(was)
	maps.Copy(paths, is)
	var out bytes.Buffer
	for _, path := range slices.Sorted(maps.Keys(paths)) {
		writeFileDiff(&out, path, was[path], is[path])
	}
	return out.Bytes()
}

// byPath gives each of files by its path.
func byPath(files []File) map[string]*File {
	paths := make(map[string]*File, len(files))
	for index := range files {
		paths[files[index].Path] = &files[index]
	}
	return paths
}

// writeFileDiff writes how the file at path differs, as it was before and as it is after, each nil where the file is
// missing; nothing when the two are the same, and nothing of what it held when it's only before.
func writeFileDiff(out *bytes.Buffer, path string, was, is *File) {
	if was != nil && is != nil && was.Mode.Perm() == is.Mode.Perm() && bytes.Equal(was.Data, is.Data) {
		return
	}
	fmt.Fprintf(out, "diff a/%s b/%s\n", path, path)
	oldName, newName := "a/"+path, "b/"+path
	var oldData []byte
	switch {
	case is == nil:
		fmt.Fprintf(out, "deleted file mode %04o\n", uint32(was.Mode.Perm()))
		return
	case was == nil:
		fmt.Fprintf(out, "new file mode %04o\n", uint32(is.Mode.Perm()))
		oldName = "/dev/null"
	default:
		if was.Mode.Perm() != is.Mode.Perm() {
			fmt.Fprintf(out, "old mode %04o\nnew mode %04o\n", uint32(was.Mode.Perm()), uint32(is.Mode.Perm()))
		}
		oldData = was.Data
	}
	switch {
	case bytes.Equal(oldData, is.Data):
	case !isText(oldData) || !isText(is.Data):
		fmt.Fprintf(out, "Binary files %s and %s differ\n", oldName, newName)
	default:
		fmt.Fprintf(out, "--- %s\n+++ %s\n", oldName, newName)
		writeHunks(out, linesOf(oldData), linesOf(is.Data))
	}
}

// isText reports whether data is text a diff shows line by line: UTF-8, with no NUL.
func isText(data []byte) bool {
	return utf8.Valid(data) && bytes.IndexByte(data, 0) < 0
}

// linesOf splits data into its lines, each with its line break; the last has none when data doesn't end in one.
func linesOf(data []byte) []string {
	var lines []string
	for len(data) > 0 {
		end := bytes.IndexByte(data, '\n') + 1
		if end == 0 {
			end = len(data)
		}
		lines = append(lines, string(data[:end]))
		data = data[end:]
	}
	return lines
}

// contextLines is how many unchanged lines a hunk shows on either side of its changes, as diff -u does: changes with
// no more than twice as many unchanged lines between them share a hunk.
const contextLines = 3

// writeHunks writes the hunks that make the lines x into the lines y.
func writeHunks(out *bytes.Buffer, x, y []string) {
	edits := changes(x, y)
	for start := 0; start < len(edits); {
		end := start + 1
		for end < len(edits) && edits[end].x0-edits[end-1].x1 <= 2*contextLines {
			end++
		}
		first, last := edits[start], edits[end-1]
		x0, x1 := max(0, first.x0-contextLines), min(len(x), last.x1+contextLines)
		// The lines around the changes are the same in x and y, so y's part of the hunk is as long around them.
		y0, y1 := first.y0-(first.x0-x0), last.y1+(x1-last.x1)
		fmt.Fprintf(out, "@@ -%s +%s @@\n", hunkRange(x0, x1), hunkRange(y0, y1))
		at := x0
		for _, edit := range edits[start:end] {
			writeLines(out, ' ', x[at:edit.x0])
			writeLines(out, '-', x[edit.x0:edit.x1])
			writeLines(out, '+', y[edit.y0:edit.y1])
			at = edit.x1
		}
		writeLines(out, ' ', x[at:x1])
		start = end
	}
}

// hunkRange is the lines from up to to of a file, counted from 0, as a hunk's header gives them: the first, counted
// from 1, and how many, left out when it's one; or, for none, the line before them and 0.
func hunkRange(from, to int) string {
	switch to - from {
	case 0:
		return strconv.Itoa(from) + ",0"
	case 1:
		return strconv.Itoa(from + 1)
	}
	return strconv.Itoa(from+1) + "," + strconv.Itoa(to-from)
}

// writeLines writes each of lines after mark, and says so after a last line with no line break.
func writeLines(out *bytes.Buffer, mark byte, lines []string) {
	for _, line := range lines {
		out.WriteByte(mark)
		out.WriteString(line)
		if line[len(line)-1] != '\n' {
			out.WriteString("\n\\ No newline at end of file\n")
		}
	}
}

// change is one change from the lines x to the lines y: x[x0:x1] become y[y0:y1].
type change struct {
	x0, x1, y0, y1 int
}

// changes gives the changes that make the lines x into the lines y, in order, with the same lines between them. It
// anchors on the lines each holds once, as many of them as stay in order in both, and takes the same lines on either
// side of each anchor as the same: so it takes time near n log n for n lines, whatever they hold, and shows a moved
// or repeated block as a person would, though not always in the fewest lines.
func changes(x, y []string) []change {
	var found []change
	i, j := 0, 0 // the lines of x and of y taken as the same so far
	for _, anchor := range append(anchors(x, y), [2]int{len(x), len(y)}) {
		ax, ay := anchor[0], anchor[1]
		if ax < i {
			continue // among the same lines after an earlier anchor already
		}
		for i < ax && j < ay && x[i] == y[j] {
			i, j = i+1, j+1
		}
		ex, ey := ax, ay
		for ex > i && ey > j && x[ex-1] == y[ey-1] {
			ex, ey = ex-1, ey-1
		}
		if i < ex || j < ey {
			found = append(found, change{x0: i, x1: ex, y0: j, y1: ey})
		}
		i, j = ax, ay
		for i < len(x) && j < len(y) && x[i] == y[j] {
			i, j = i+1, j+1
		}
	}
	return found
}

// anchors gives the lines x and y each hold once, as pairs of their places in x and y: the most of them that are in
// the same order in both, in that order.
func anchors(x, y []string) [][2]int {
	type seen struct{ inX, inY, atY int }
	counts := make(map[string]*seen, len(x))
	for _, line := range x {
		if counts[line] == nil {
			counts[line] = &seen{}
		}
		counts[line].inX++
	}
	for at, line := range y {
		if count := counts[line]; count != nil {
			count.inY++
			count.atY = at
		}
	}
	var once [][2]int // in the order of x
	for at, line := range x {
		if count := counts[line]; count.inX == 1 && count.inY == 1 {
			once = append(once, [2]int{at, count.atY})
		}
	}
	return longestRising(once)
}

// longestRising gives the longest run of pairs, in their order, whose second places rise, found as patience sorting
// finds it: pairs come in the order of their first places, and no two share a second.
func longestRising(pairs [][2]int) [][2]int {
	var ends []int                    // ends[k]: the pair that ends the run of k+1 found with the lowest end
	before := make([]int, len(pairs)) // the pair before each in its run, or -1
	for at, pair := range pairs {
		k, _ := slices.BinarySearchFunc(ends, pair[1], func(end, second int) int {
			return cmp.Compare(pairs[end][1], second)
		})
		before[at] = -1
		if k > 0 {
			before[at] = ends[k-1]
		}
		if k == len(ends) {
			ends = append(ends, at)
		} else {
			ends[k] = at
		}
	}
	if len(ends) == 0 {
		return nil
	}
	run := make([][2]int, len(ends))
	for k, at := len(ends)-1, ends[len(ends)-1]; k >= 0; k, at = k-1, before[at] {
		run[k] = pairs[at]
	}
	return run
}
