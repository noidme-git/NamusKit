package cases_test

import (
	"errors"
	"reflect"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// allStates are a case's six states.
var allStates = []cases.State{cases.Received, cases.Acknowledged, cases.Held, cases.Reviewing, cases.Decided,
	cases.Closed}

// allowedMoves are the moves a case's states allow, written out apart from the code: every other pair is refused.
// A case opens received and is acknowledged before anything else; it may be held, reviewed and decided, held again
// while it's reviewed, appealed once decided (back to reviewing), and closed once decided.
var allowedMoves = map[[2]cases.State]bool{
	{cases.Received, cases.Acknowledged}:  true,
	{cases.Acknowledged, cases.Held}:      true,
	{cases.Acknowledged, cases.Reviewing}: true,
	{cases.Acknowledged, cases.Decided}:   true,
	{cases.Held, cases.Reviewing}:         true,
	{cases.Held, cases.Decided}:           true,
	{cases.Reviewing, cases.Held}:         true,
	{cases.Reviewing, cases.Decided}:      true,
	{cases.Decided, cases.Reviewing}:      true,
	{cases.Decided, cases.Closed}:         true,
}

func TestEachMoveIsAllowedOrRefused(t *testing.T) {
	for _, from := range allStates {
		for _, to := range allStates {
			want := allowedMoves[[2]cases.State{from, to}]
			if got := cases.CanMove(from, to); got != want {
				t.Errorf("CanMove(%s, %s) = %v, want %v", from, to, got, want)
			}
		}
	}
	for _, unknown := range []cases.State{"", "open", "Received"} {
		if cases.CanMove(unknown, cases.Acknowledged) || cases.CanMove(cases.Received, unknown) {
			t.Errorf("CanMove allows a move from or to %q, which isn't a state", unknown)
		}
	}
}

// caseIn is a case that has moved through states, a minute apart, from 1,800,000,000 seconds.
func caseIn(states ...cases.State) cases.Case {
	c := cases.Case{ID: "g-1", Kind: cases.Grievance}
	for index, state := range states {
		c.Trail = append(c.Trail, cases.Step{State: state, At: at(1_800_000_000 + 60*int64(index))})
	}
	return c
}

// pathTo is a shortest list of states from received to state, as the allowed moves give one: a new list each time.
func pathTo(state cases.State) []cases.State {
	return map[cases.State][]cases.State{
		cases.Received:     {cases.Received},
		cases.Acknowledged: {cases.Received, cases.Acknowledged},
		cases.Held:         {cases.Received, cases.Acknowledged, cases.Held},
		cases.Reviewing:    {cases.Received, cases.Acknowledged, cases.Reviewing},
		cases.Decided:      {cases.Received, cases.Acknowledged, cases.Decided},
		cases.Closed:       {cases.Received, cases.Acknowledged, cases.Decided, cases.Closed},
	}[state]
}

func TestMoveTakesOnlyAllowedMoves(t *testing.T) {
	for _, from := range allStates {
		for _, to := range allStates {
			c := caseIn(pathTo(from)...)
			when := c.Trail[len(c.Trail)-1].At.Add(90 * time.Second)
			moved, err := c.Move(to, when)
			if allowedMoves[[2]cases.State{from, to}] {
				want := append(append([]cases.Step(nil), c.Trail...), cases.Step{State: to, At: when})
				if err != nil || !reflect.DeepEqual(moved.Trail, want) {
					t.Errorf("%s to %s: %v, %v; want the step added", from, to, moved.Trail, err)
				}
				continue
			}
			if !errors.Is(err, cases.NotAMove) || !reflect.DeepEqual(moved, cases.Case{}) {
				t.Errorf("%s to %s: %#v, %v; want NotAMove and no case", from, to, moved, err)
			}
		}
	}
}

func TestMoveKeepsTheCaseItCameFrom(t *testing.T) {
	c := caseIn(cases.Received, cases.Acknowledged, cases.Reviewing)
	c.Trail = c.Trail[:2:3] // room for a third step, which a move must not write into
	before := append([]cases.Step(nil), c.Trail...)
	held, err := c.Move(cases.Held, at(1_800_000_600))
	if err != nil {
		t.Fatalf("Move: %v", err)
	}
	decided, err := c.Move(cases.Decided, at(1_800_000_600))
	if err != nil {
		t.Fatalf("Move: %v", err)
	}
	if !reflect.DeepEqual(c.Trail, before) || held.State() != cases.Held || decided.State() != cases.Decided {
		t.Errorf("after two moves from one case: %v, %v and %v", c.Trail, held.Trail, decided.Trail)
	}
}

func TestMoveRefusesATimeItCantHold(t *testing.T) {
	c := caseIn(cases.Received)
	tests := []struct {
		name string
		at   time.Time
		want error // nil: the move is taken, at the time to the second, in UTC
	}{
		{"at the same second as the step before", at(1_800_000_000), nil},
		{"with a fraction of a second, in another zone", time.Unix(1_800_000_060, 500).In(time.FixedZone("", 19800)),
			nil},
		{"before the step before", at(1_799_999_999), cases.EarlierStep},
		{"the zero time", time.Time{}, cases.BadTime},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			moved, err := c.Move(cases.Acknowledged, test.at)
			if !errors.Is(err, test.want) {
				t.Fatalf("Move: %v, want %v", err, test.want)
			}
			if test.want == nil && moved.Trail[1].At != at(test.at.Unix()) {
				t.Errorf("Move kept %v, want %v", moved.Trail[1].At, at(test.at.Unix()))
			}
		})
	}
	if _, err := (cases.Case{ID: "g-1", Kind: cases.Grievance}).Move(cases.Acknowledged, at(1)); !errors.Is(err,
		cases.NotAMove) {
		t.Errorf("Move on a case with no trail: %v, want NotAMove", err)
	}
	if _, err := c.Move("open", at(1_800_000_060)); !errors.Is(err, cases.NotAMove) {
		t.Errorf("Move to a state that isn't one: %v, want NotAMove", err)
	}
}

func TestATrailTakesOnlyAllowedMoves(t *testing.T) {
	const opened = `{"id":"g-1","kind":"grievance","trail":[{"state":"received","at":1800000000},`
	tests := []struct {
		name string
		raw  string
		want strict.Errors // nil: the case is read
	}{
		{"an appeal, decided again, then closed", opened + `{"state":"acknowledged","at":1800000060},` +
			`{"state":"decided","at":1800000120},{"state":"reviewing","at":1800000180},` +
			`{"state":"decided","at":1800000240},{"state":"closed","at":1800000300}]}`, nil},
		{"a decision before it's acknowledged", opened + `{"state":"decided","at":1800000060}]}`,
			strict.Errors{{Path: "$.trail[1].state", Problem: cases.NotAMove}}},
		{"a step to where it stands", opened + `{"state":"received","at":1800000060}]}`,
			strict.Errors{{Path: "$.trail[1].state", Problem: cases.NotAMove}}},
		{"a step after it closed", opened + `{"state":"acknowledged","at":1800000060},` +
			`{"state":"decided","at":1800000120},{"state":"closed","at":1800000180},` +
			`{"state":"reviewing","at":1800000240}]}`,
			strict.Errors{{Path: "$.trail[4].state", Problem: cases.NotAMove}}},
		{"a step after one it can't read isn't compared with it", opened + `{"state":"open","at":1800000060},` +
			`{"state":"held","at":1800000120}]}`,
			strict.Errors{{Path: "$.trail[1].state", Problem: cases.BadState}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseCase", []byte(test.raw))
			_, err := cases.ParseCase([]byte(test.raw))
			if test.want == nil {
				if err != nil {
					t.Fatalf("ParseCase: %v", err)
				}
				return
			}
			var refusals strict.Errors
			if !errors.As(err, &refusals) || !reflect.DeepEqual(refusals, test.want) {
				t.Errorf("ParseCase: %v, want %v", err, test.want)
			}
		})
	}
}

func TestEachStateHasItsTicketState(t *testing.T) {
	// The ticket's states as the reporter's device names them: waiting and failed are the device's own, before a
	// case opens, so no case gives them.
	tests := []struct {
		name   string
		states []cases.State
		want   cases.TicketState
	}{
		{"received", pathTo(cases.Received), "sent"},
		{"acknowledged", pathTo(cases.Acknowledged), "acknowledged"},
		{"held", pathTo(cases.Held), "acknowledged"},
		{"reviewing", pathTo(cases.Reviewing), "acknowledged"},
		{"held, then reviewing", append(pathTo(cases.Held), cases.Reviewing), "acknowledged"},
		{"decided", pathTo(cases.Decided), "decided"},
		{"appealed", append(pathTo(cases.Decided), cases.Reviewing), "appealed"},
		{"held while appealed", append(pathTo(cases.Decided), cases.Reviewing, cases.Held), "appealed"},
		{"decided again", append(pathTo(cases.Decided), cases.Reviewing, cases.Decided), "decided"},
		{"closed", pathTo(cases.Closed), "closed"},
		{"no trail", nil, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := caseIn(test.states...).TicketState(); got != test.want {
				t.Errorf("TicketState() = %q, want %q", got, test.want)
			}
		})
	}
	named := []cases.TicketState{cases.TicketSent, cases.TicketAcknowledged, cases.TicketDecided,
		cases.TicketAppealed, cases.TicketClosed}
	if !reflect.DeepEqual(named, []cases.TicketState{"sent", "acknowledged", "decided", "appealed", "closed"}) {
		t.Errorf("the ticket states are named %q", named)
	}
}
