package bans_test

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// chainFields are the chain's two fields of a line.
type chainFields struct {
	Prev string `json:"prev"`
	Hash string `json:"hash"`
}

// fieldsOf reads a line's chain fields, failing the test when they don't read.
func fieldsOf(t *testing.T, line string) chainFields {
	t.Helper()
	var fields chainFields
	if err := json.Unmarshal([]byte(line), &fields); err != nil {
		t.Fatalf("a line that isn't JSON: %v", err)
	}
	return fields
}

// linesOf splits a file into its lines, each with its newline.
func linesOf(data []byte) []string {
	lines := strings.SplitAfter(string(data), "\n")
	return lines[:len(lines)-1]
}

// fourLines is a ban file of four entries.
func fourLines(t *testing.T) []string {
	t.Helper()
	data, err := bans.Parse(nil).Append(
		entry(bans.Key, keyA, "spam.repeat", 0),
		entry(bans.Key, keyB, "spam.repeat", time.Minute),
		entry(bans.Event, idC, "listing.prohibited", 2*time.Minute),
		entry(bans.Hash, hashE, "blob.illegal", 3*time.Minute),
	)
	if err != nil {
		t.Fatal(err)
	}
	return linesOf(data)
}

func TestEachLinesHashCoversItAndTheLineBefore(t *testing.T) {
	lines := fourLines(t)
	previous := strings.Repeat("0", 64)
	for number, line := range lines {
		fields := fieldsOf(t, line)
		if fields.Prev != previous {
			t.Errorf("line %d: prev %q, want the line before's hash %q", number+1, fields.Prev, previous)
		}
		suffix := `,"hash":"` + fields.Hash + `"}` + "\n"
		covered, ends := strings.CutSuffix(line, suffix)
		if !ends {
			t.Fatalf("line %d doesn't end with its hash: %q", number+1, line)
		}
		sum := sha256.Sum256([]byte(covered))
		if want := hex.EncodeToString(sum[:]); fields.Hash != want {
			t.Errorf("line %d: hash %q, want the SHA-256 of what comes before it, %q", number+1, fields.Hash, want)
		}
		previous = fields.Hash
	}
}

func TestAnEditBreaksTheChainWhereItIs(t *testing.T) {
	lines := fourLines(t)
	another, err := bans.Parse(nil).Append(entry(bans.Key, idD, "spam.repeat", 0))
	if err != nil {
		t.Fatal(err)
	}
	// rehashed is line with its hash made again to cover what an edit left, as someone who knows the format would.
	rehashed := func(line string) string {
		covered := line[:strings.LastIndex(line, `,"hash":"`)]
		sum := sha256.Sum256([]byte(covered))
		return covered + `,"hash":"` + hex.EncodeToString(sum[:]) + `"}` + "\n"
	}
	tests := []struct {
		name  string
		lines []string
		want  []bans.Problem
		keys  []string // the keys the list bans
	}{
		{"no edit", lines, nil, []string{keyA, keyB}},
		{"a value changed by hand", []string{lines[0], strings.Replace(lines[1], keyB, idD, 1), lines[2], lines[3]},
			[]bans.Problem{{Line: 2, Fault: bans.Edited}}, []string{keyA}},
		{"a why changed by hand", []string{lines[0], strings.Replace(lines[1], "spam.repeat", "spam.other", 1),
			lines[2], lines[3]}, []bans.Problem{{Line: 2, Fault: bans.Edited}}, []string{keyA}},
		{"a space added", []string{lines[0], strings.Replace(lines[1], `,"why"`, `, "why"`, 1), lines[2],
			lines[3]}, []bans.Problem{{Line: 2, Fault: bans.Edited}}, []string{keyA}},
		{"a line edited and its hash made again", []string{lines[0],
			rehashed(strings.Replace(lines[1], keyB, idD, 1)), lines[2], lines[3]},
			[]bans.Problem{{Line: 3, Fault: bans.Unlinked}}, []string{keyA, idD}},
		{"a line removed", []string{lines[0], lines[2], lines[3]},
			[]bans.Problem{{Line: 2, Fault: bans.Unlinked}}, []string{keyA}},
		{"a line emptied, which the next line shows", []string{lines[0], "\n", lines[2], lines[3]},
			[]bans.Problem{{Line: 3, Fault: bans.Unlinked}}, []string{keyA}},
		{"the first line removed, which the file alone can't show", lines[1:], nil, []string{keyB}},
		{"the last line removed, which the file alone can't show", lines[:3], nil, []string{keyA, keyB}},
		{"two lines swapped", []string{lines[0], lines[2], lines[1], lines[3]},
			[]bans.Problem{{Line: 2, Fault: bans.Unlinked}, {Line: 3, Fault: bans.Unlinked},
				{Line: 4, Fault: bans.Unlinked}}, []string{keyA, keyB}},
		{"a line added from another chain", []string{lines[0], lines[1], string(another), lines[2], lines[3]},
			[]bans.Problem{{Line: 3, Fault: bans.Unlinked}, {Line: 4, Fault: bans.Unlinked}},
			[]string{keyA, keyB, idD}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParse", []byte(strings.Join(test.lines, "")))
			list, problems := parseFile([]byte(strings.Join(test.lines, "")))
			if !slices.Equal(problems, test.want) {
				t.Errorf("problems %v, want %v", problems, test.want)
			}
			for _, key := range []string{keyA, keyB, idD} {
				if _, banned := list.Match(bans.Key, key, day.Add(time.Hour)); banned != slices.Contains(test.keys, key) {
					t.Errorf("key %.4s… banned: %v", key, banned)
				}
			}
		})
	}
}

func TestASnapshotAndTheLinesAfterItVerify(t *testing.T) {
	data, err := bans.Parse(nil).Append(
		until(entry(bans.Key, keyA, "spam.repeat", 0), time.Hour),
		entry(bans.Key, keyB, "spam.repeat", 0),
		lift(bans.Key, keyB, time.Minute),
		entry(bans.Event, idC, "listing.prohibited", 0),
		entry(bans.Vanished, idD, "request.vanish", 0),
		entry(bans.Event, idC, "listing.duplicate", 2*time.Minute),
	)
	if err != nil {
		t.Fatal(err)
	}
	now := day.Add(2 * time.Hour)
	snapshot, err := bans.Parse(data).Snapshot(now)
	if err != nil {
		t.Fatal(err)
	}
	lines := linesOf(data)
	if got, want := fieldsOf(t, linesOf(snapshot)[0]).Prev, fieldsOf(t, lines[len(lines)-1]).Hash; got != want {
		t.Errorf("the snapshot's first line follows %q, want the compacted list's last line, %q", got, want)
	}
	compacted := bans.Parse(snapshot)
	if problems := compacted.Problems(); len(problems) != 0 {
		t.Fatalf("the snapshot's problems: %v", problems)
	}
	want := []bans.Entry{
		entry(bans.Vanished, idD, "request.vanish", 0),
		entry(bans.Event, idC, "listing.duplicate", 2*time.Minute),
	}
	if got := compacted.Entries(); !slices.EqualFunc(got, want, sameEntry) {
		t.Errorf("the snapshot holds %+v, want the entries in force, %+v", got, want)
	}

	later, err := compacted.Append(entry(bans.Key, keyA, "spam.repeat", 3*time.Hour), lift(bans.Vanished, idD,
		3*time.Hour))
	if err != nil {
		t.Fatal(err)
	}
	testkit.CheckSeeds(t, "FuzzParse", data, append(snapshot, later...))
	list, problems := parseFile(append(snapshot, later...))
	if len(problems) != 0 {
		t.Errorf("a snapshot and the lines after it: problems %v", problems)
	}
	if _, banned := list.Match(bans.Key, keyA, day.Add(4*time.Hour)); !banned {
		t.Errorf("a line after the snapshot isn't in force")
	}
	if _, banned := list.Match(bans.Vanished, idD, day.Add(4*time.Hour)); banned {
		t.Errorf("a lift after the snapshot doesn't lift")
	}
	if empty, err := bans.Parse(nil).Snapshot(now); err != nil || len(empty) != 0 {
		t.Errorf("the empty list's snapshot: %q, %v", empty, err)
	}
}
