package casejournal_test

import (
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
)

func TestAChangeIsByAMemberOfStaffOrAModule(t *testing.T) {
	tests := []struct {
		name string
		by   casejournal.Actor
		want error
	}{
		{"a member of staff", "staff:7f3a", nil},
		{"a module", "system:auto-hold", nil},
		{"the longest actor", casejournal.Actor("staff:" + strings.Repeat("a", 122)), nil},
		{"no actor", "", casejournal.ErrActor},
		{"an identity that doesn't say whose", "7f3a", casejournal.ErrActor},
		{"a kind that is neither", "robot:auto-hold", casejournal.ErrActor},
		{"staff with no identity", "staff:", casejournal.ErrActor},
		{"a module with no name", "system:", casejournal.ErrActor},
		{"the journal's own actor", "system:journal", casejournal.ErrActor},
		{"an actor too long", casejournal.Actor("staff:" + strings.Repeat("a", 123)), casejournal.ErrActor},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store := h.open()
			defer closeStore(t, store)
			file := openCase(t, store, report("report-1"), "system:intake")
			apply := func(op casejournal.Op) func() error {
				return func() error {
					_, err := store.Apply(file.Number, op, test.by)
					return err
				}
			}
			changes := []struct {
				name   string
				change func() error
			}{
				{"OpenCase", func() error {
					_, err := store.OpenCase(report("report-2"), test.by)
					return err
				}},
				{"Apply's Move", apply(casejournal.Move(cases.Acknowledged))},
				{"Apply's Trace", apply(casejournal.Trace(casejournal.Traces{Devices: []string{deviceE}}))},
				{"Apply's Shred", apply(casejournal.Shred())},
				{"Apply's Refer", apply(casejournal.Refer(officers))},
			}
			for _, change := range changes {
				if err := change.change(); !errors.Is(err, test.want) {
					t.Errorf("%s by %q: got %v, want %v", change.name, test.by, err, test.want)
				}
			}
			want := 1 + len(changes)
			if test.want != nil {
				want = 1
			}
			if got := verified(t, store); got.Lines != want {
				t.Errorf("the journal has %d lines, want %d", got.Lines, want)
			}
		})
	}
}

// TestIsStaffTellsAMemberOfStaffFromAModule: IsStaff takes only a member of staff by an identity the rule takes, so a
// program that names a member, as a session for one does, checks the name with the store's own rule before it gives
// the store a change by them.
func TestIsStaffTellsAMemberOfStaffFromAModule(t *testing.T) {
	tests := []struct {
		by   casejournal.Actor
		want bool
	}{
		{"staff:7f3a", true},
		{"staff:counsel.office-2:a_b", true},
		{casejournal.Actor("staff:" + strings.Repeat("a", 122)), true},
		{casejournal.Actor("staff:" + strings.Repeat("a", 123)), false},
		{"staff:", false},
		{"staff:7f 3a", false},
		{"staff:7f3a\n", false},
		{"system:auto-hold", false},
		{"system:journal", false},
		{"7f3a", false},
		{"", false},
	}
	for _, test := range tests {
		if got := test.by.IsStaff(); got != test.want {
			t.Errorf("%q.IsStaff() = %t, want %t", test.by, got, test.want)
		}
	}
}

func TestOpenRefusesALineByAnActorWhoDoesntWriteIt(t *testing.T) {
	// threeLines' journal, closed: line 3 moves the case by staff:alice, and line 5 is the checkpoint Close makes.
	byInstead := func(actor string) func(t *testing.T, lines []string) []string {
		return func(_ *testing.T, lines []string) []string {
			lines[2] = rehash(strings.Replace(lines[2], `"actor":"staff:alice"`, `"actor":"`+actor+`"`, 1))
			return lines
		}
	}
	tests := []struct {
		name string
		edit func(t *testing.T, lines []string) []string
		line int
	}{
		{"a move by no actor, hashed again", byInstead(""), 3},
		{"a move by an actor that isn't one, hashed again", byInstead("alice"), 3},
		{"a move by the journal's own actor, hashed again", byInstead("system:journal"), 3},
		{"a checkpoint by a member of staff, signed with the audit key", func(t *testing.T, lines []string) []string {
			return append(lines, forgedCheckpoint(t, lines, "staff:alice", signingKey("audit"),
				start.Add(3*time.Minute)))
		}, 6},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			closeStore(t, threeLines(t, h))
			h.write(test.edit(t, h.lines()))
			store, err := casejournal.Open(h.options())
			if err == nil {
				store.Close()
				t.Fatal("Open took the line")
			}
			if found := breakOf(t, err); found.Line != test.line || !errors.Is(err, casejournal.ErrDamaged) {
				t.Errorf("Open found line %d: %v; want line %d: %v", found.Line, found.Problem, test.line,
					casejournal.ErrDamaged)
			}
		})
	}
}
