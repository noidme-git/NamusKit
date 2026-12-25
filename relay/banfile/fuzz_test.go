package banfile_test

import (
	"bytes"
	"errors"
	"os"
	"reflect"
	"regexp"
	"slices"
	"strconv"
	"testing"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// faults are the faults of a ban file's lines, as package bans renders them.
const faults = `(a line that isn't an entry|a line its hash doesn't cover|` +
	`a line that doesn't follow the line before it)`

// reports are what the package writes on a log or in an error about a file named "bans", by its doc: counts, the
// first problem by its number, and nothing of what the file holds.
type reports struct {
	unreadable, counted, cut, ended *regexp.Regexp
}

// newReports compiles the reports.
func newReports() reports {
	return reports{
		unreadable: regexp.MustCompile(`^banfile: a file whose lines hold no entry: ([0-9]+) lines?; ` +
			`the first: (line [0-9]+: ` + faults + `)$`),
		counted: regexp.MustCompile(`^banfile bans: skipped ([0-9]+) lines?, and kept ([0-9]+) lines? out of the ` +
			`chain; the first: (line [0-9]+: ` + faults + `)$`),
		cut: regexp.MustCompile(`^banfile bans: cut off a torn last line of ([0-9]+) bytes, which a writer stopped ` +
			`in the middle of its write left$`),
		ended: regexp.MustCompile(`^banfile bans: ended a last line that had no newline, as an editor may save it$`),
	}
}

// FuzzFile reads any bytes as a ban file through both of the package's sides, and holds each to its doc: ParseFile,
// as a Reader loads the file (checkParseFile), and a Writer that appends to it (checkWriter). A file is refused when
// package bans skips lines of it and keeps no entry; neither side reads it then, and the writer writes nothing. Its
// seeds hold the files the unit tables put at the path, and a file of three lines, the last two swapped.
func FuzzFile(f *testing.F) {
	data, err := bans.Parse(nil).Append(ban(1), ban(2), ban(3))
	if err != nil {
		f.Fatal(err)
	}
	three := bytes.SplitAfter(data, []byte("\n"))
	testkit.CheckSeeds(f, f.Name(), slices.Concat(three[0], three[2], three[1]))
	said := newReports()
	f.Fuzz(func(t *testing.T, data []byte) {
		parsed := bans.Parse(data)
		refused := len(parsed.Problems()) > 0 && len(parsed.Entries()) == 0
		checkParseFile(t, said, data, parsed, refused)
		checkWriter(t, said, data, parsed, refused)
	})
}

// checkParseFile holds ParseFile to its doc: a refused file is ErrUnreadable, which names how many lines and the first
// by its number, and nothing is logged; any other gives the list package bans parses, and one log line, counting the
// lines skipped and those out of the chain, when it has problems.
func checkParseFile(t *testing.T, said reports, data []byte, parsed *bans.List, refused bool) {
	t.Helper()
	log := &lines{}
	list, err := banfile.ParseFile("bans", data, log.log)
	problems := parsed.Problems()
	if refused {
		match := said.unreadable.FindStringSubmatch(errorText(err))
		if !errors.Is(err, banfile.ErrUnreadable) || list != nil || len(log.kept) != 0 || match == nil ||
			match[1] != strconv.Itoa(len(problems)) || match[2] != problems[0].String() {
			t.Errorf("ParseFile of a file of no entry and %v: %v, a list %v, and logged %q", problems, err,
				list != nil, log.kept)
		}
		return
	}
	if err != nil || list == nil || !slices.Equal(list.Problems(), problems) || list.Torn() != parsed.Torn() ||
		!reflect.DeepEqual(list.Entries(), parsed.Entries()) {
		t.Fatalf("ParseFile: %v; want package bans' list", err)
	}
	skipped, unlinked := 0, 0
	for _, p := range problems {
		if p.Fault == bans.Unlinked {
			unlinked++
		} else {
			skipped++
		}
	}
	if len(problems) == 0 {
		if len(log.kept) != 0 {
			t.Errorf("logged %q for a file with no problem", log.kept)
		}
		return
	}
	if len(log.kept) != 1 {
		t.Fatalf("logged %q; want one line for the file's problems, %v", log.kept, problems)
	}
	if match := said.counted.FindStringSubmatch(log.kept[0]); match == nil || match[1] != strconv.Itoa(skipped) ||
		match[2] != strconv.Itoa(unlinked) || match[3] != problems[0].String() {
		t.Errorf("logged %q; want %d lines skipped, %d out of the chain, and the first, %s", log.kept[0], skipped,
			unlinked, problems[0])
	}
}

// checkWriter puts data at a path and holds a Writer's Append to its doc: a refused file is ErrUnreadable and is left
// as it was; any other keeps every byte but a torn last line, which it cuts off, ends any other last line that has
// no newline, appends the line package bans builds after the list's last, and logs, without the file's text, which
// of the two it did, if either. Read again, the file has the problems it had, no torn line, and one entry more.
func checkWriter(t *testing.T, said reports, data []byte, parsed *bans.List, refused bool) {
	t.Helper()
	path := banFile(t)
	if err := os.WriteFile(path, data, 0o600); err != nil {
		t.Fatal(err)
	}
	log := &lines{}
	err := banfile.NewWriter(path, log.log).Append(ban(9))
	after := read(t, path)
	if refused {
		if !errors.Is(err, banfile.ErrUnreadable) || !bytes.Equal(after, data) || len(log.kept) != 0 {
			t.Errorf("Append to a file of no entry: %v, the file %v as it was, and logged %q", err,
				bytes.Equal(after, data), log.kept)
		}
		return
	}
	if err != nil {
		t.Fatalf("Append: %v", err)
	}
	next, err := parsed.Append(ban(9))
	if err != nil {
		t.Fatal(err)
	}
	base, logged := slices.Clone(data[:len(data)-parsed.Torn()]), said.ended
	switch {
	case parsed.Torn() > 0:
		logged = said.cut
	case len(base) > 0 && base[len(base)-1] != '\n':
		base = append(base, '\n')
	default:
		logged = nil
	}
	if want := append(base, next...); !bytes.Equal(after, want) {
		t.Errorf("Append left %d bytes, %q; want %d, %q", len(after), after[max(0, len(after)-200):], len(want),
			want[max(0, len(want)-200):])
	}
	switch match := regexpMatch(logged, log.kept); {
	case logged == nil && len(log.kept) != 0, logged != nil && match == nil:
		t.Errorf("logged %q; want a line by %v", log.kept, logged)
	case logged == said.cut && match[1] != strconv.Itoa(parsed.Torn()):
		t.Errorf("logged %q; want the torn line's %d bytes", log.kept, parsed.Torn())
	}
	again := bans.Parse(after)
	if !slices.Equal(again.Problems(), parsed.Problems()) || again.Torn() != 0 ||
		len(again.Entries()) != len(parsed.Entries())+1 {
		t.Errorf("after Append the file reads with %v, a torn line of %d bytes and %d entries; want %v, none and %d",
			again.Problems(), again.Torn(), len(again.Entries()), parsed.Problems(), len(parsed.Entries())+1)
	}
}

// regexpMatch is the submatches of the one line of kept that pattern matches; nil when there isn't one line, or no
// pattern.
func regexpMatch(pattern *regexp.Regexp, kept []string) []string {
	if pattern == nil || len(kept) != 1 {
		return nil
	}
	return pattern.FindStringSubmatch(kept[0])
}

// errorText is err's text; "" for nil.
func errorText(err error) string {
	if err == nil {
		return ""
	}
	return err.Error()
}
