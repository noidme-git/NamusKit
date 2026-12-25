package cases_test

import (
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// ticketRules are the tickets area's rules, as each case's input names its rule: the ticket number the reporter's
// device works out from a report's ID, its reading of one a person types, the moves between a ticket's states, and
// the digest of a report's record. This package's tests read the first three; relay/intake's reads the digests.
var ticketRules = []string{"number", "reading", "move", "digest"}

// ticketCases are the tickets area's cases of rule; a case of a rule ticketRules doesn't name fails t, as no test
// would read it.
func ticketCases(t *testing.T, rule string) vectors.Area {
	t.Helper()
	return vectors.Require(t, "tickets").Where(t, "rule", rule, ticketRules...)
}

// ticketNumberInput is a report's ID, whose ticket number the reporter's device works out.
type ticketNumberInput struct {
	Rule     string `json:"rule"`
	ReportID string `json:"reportID"`
}

// ticketNumberExpect is a ticket number as the device writes it, or null where it gives none.
type ticketNumberExpect struct {
	Number *string `json:"number"`
}

// A report's case opens with exactly the IDs the reporter's device gives a ticket number, 1 to 128 bytes compared as
// they are, and its ticket number is the device's, which ParseTicketNumber reads back; an ID the device gives none,
// empty or longer than 128 bytes, is refused, at the case's ID alone: an empty one as none, a longer one as no
// identifier. The kit has written the area, so a run without it fails.
func TestTicketNumberVectors(t *testing.T) {
	ticketCases(t, "number").Run(t, func(t *testing.T, c vectors.Case) {
		var input ticketNumberInput
		var expect ticketNumberExpect
		c.Decode(t, &input, &expect)
		report := newCase("")
		report.ID = input.ReportID
		opened, err := cases.Open(report, at(1_800_000_000), nil)
		if expect.Number == nil {
			want := strict.Errors{{Path: "$.id", Problem: cases.BadIdentifier}}
			if input.ReportID == "" {
				want[0].Problem = cases.NoValue
			}
			var refusals strict.Errors
			if !errors.As(err, &refusals) || !slices.Equal(refusals, want) {
				t.Fatalf("Open = %v; the device gives the ID no number, so want %v", err, want)
			}
			return
		}
		if err != nil {
			t.Fatalf("Open: %v; the device gives the ID the number %s", err, *expect.Number)
		}
		number := cases.TicketNumberOf(opened.ID)
		if number.String() != *expect.Number {
			t.Fatalf("TicketNumberOf = %s; the device's is %s", number, *expect.Number)
		}
		if read, err := cases.ParseTicketNumber(*expect.Number); err != nil || read != number {
			t.Fatalf("ParseTicketNumber(%q) = %s, %v; want %s", *expect.Number, read, err, number)
		}
	})
}

// ticketReadingInput is text a person types as a ticket number.
type ticketReadingInput struct {
	Rule string `json:"rule"`
	Text string `json:"text"`
}

// ParseTicketNumber reads what a person types as the reporter's device reads it: as the number the device reads, in
// the form the device writes it, or, where the device reads none, as NotATicketNumber. The kit has written the area,
// so a run without it fails.
func TestTicketReadingVectors(t *testing.T) {
	ticketCases(t, "reading").Run(t, func(t *testing.T, c vectors.Case) {
		var input ticketReadingInput
		var expect ticketNumberExpect
		c.Decode(t, &input, &expect)
		number, err := cases.ParseTicketNumber(input.Text)
		switch {
		case expect.Number == nil:
			if !errors.Is(err, cases.NotATicketNumber) {
				t.Fatalf("ParseTicketNumber = %s, %v; the device reads no number, so want %s", number, err,
					cases.NotATicketNumber)
			}
		case err != nil || number.String() != *expect.Number:
			t.Fatalf("ParseTicketNumber = %s, %v; the device reads %s", number, err, *expect.Number)
		}
	})
}

// ticketMoveInput is a move between two of a ticket's states, as the reporter's device names them.
type ticketMoveInput struct {
	Rule string `json:"rule"`
	From string `json:"from"`
	To   string `json:"to"`
}

// ticketMoveExpect is whether the device's map of a ticket's states allows the move.
type ticketMoveExpect struct {
	Allowed bool `json:"allowed"`
}

// beforeACase are the ticket states the reporter's device has before a case opens: waiting, before it sends the
// report, and failed, when the report is refused. No case gives them.
var beforeACase = []cases.TicketState{"waiting", "failed"}

// ticketMoves are the ticket states a case gives, each its TicketState, and the changes of ticket state its moves
// make, found by moving a case from Open through every move Move allows: once for each pair of a state and a ticket
// state, which together say every move a case may make next.
func ticketMoves(t *testing.T) (gives map[cases.TicketState]bool, makes map[[2]cases.TicketState]bool) {
	t.Helper()
	opened, err := cases.Open(newCase(""), at(1_800_000_000), nil)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	type standing struct {
		state  cases.State
		ticket cases.TicketState
	}
	gives = map[cases.TicketState]bool{opened.TicketState(): true}
	makes = map[[2]cases.TicketState]bool{}
	seen := map[standing]bool{{opened.State(), opened.TicketState()}: true}
	for queue := []cases.Case{opened}; len(queue) > 0; queue = queue[1:] {
		from := queue[0]
		for _, to := range allStates {
			next, err := from.Move(to, from.Trail[len(from.Trail)-1].At.Add(time.Minute))
			switch {
			case errors.Is(err, cases.NotAMove):
				continue
			case err != nil:
				t.Fatalf("Move(%s) from %s: %v", to, from.State(), err)
			}
			gives[next.TicketState()] = true
			if next.TicketState() != from.TicketState() {
				makes[[2]cases.TicketState{from.TicketState(), next.TicketState()}] = true
			}
			if key := (standing{next.State(), next.TicketState()}); !seen[key] {
				seen[key] = true
				queue = append(queue, next)
			}
		}
	}
	return gives, makes
}

// The changes of ticket state a case's moves make are the moves the reporter's device allows between the ticket
// states a case gives, so the device takes each update a case's move sends, and a case makes every move the device
// awaits; a move that keeps the ticket's state, such as reviewing what's held, changes nothing, as the device's map
// allows no state to itself. The device's states before a case opens, waiting and failed, are no case's, and a case
// gives no state the device doesn't name. The kit has written the area, so a run without it fails.
func TestTicketMoveVectors(t *testing.T) {
	gives, makes := ticketMoves(t)
	moves := ticketCases(t, "move")
	named := map[cases.TicketState]bool{}
	for _, c := range moves.Cases {
		var input ticketMoveInput
		var expect ticketMoveExpect
		c.Decode(t, &input, &expect)
		named[cases.TicketState(input.From)], named[cases.TicketState(input.To)] = true, true
	}
	for state := range gives {
		if !named[state] || slices.Contains(beforeACase, state) {
			t.Errorf("a case gives the ticket state %q, which the device's moves don't name as a case's", state)
		}
	}
	moves.Run(t, func(t *testing.T, c vectors.Case) {
		var input ticketMoveInput
		var expect ticketMoveExpect
		c.Decode(t, &input, &expect)
		from, to := cases.TicketState(input.From), cases.TicketState(input.To)
		for _, state := range []cases.TicketState{from, to} {
			if !gives[state] && !slices.Contains(beforeACase, state) {
				t.Fatalf("the device names the ticket state %q, which no case gives", state)
			}
		}
		if got := makes[[2]cases.TicketState{from, to}]; gives[from] && gives[to] && got != expect.Allowed {
			t.Fatalf("a case's moves make the move from %s to %s: %t; the device allows it: %t", from, to, got,
				expect.Allowed)
		}
	})
}
