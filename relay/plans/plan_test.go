package plans_test

import (
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// planJSON is a plan as a plan is written: its ticket, its reason and its steps, each written as a step is.
func planJSON(ticket, why string, steps ...string) string {
	return `{"ticket":"` + ticket + `","why":"` + why + `","steps":[` + strings.Join(steps, ",") + `]}`
}

// moveDecided is the step a decision's plan ends with.
const moveDecided = `{"kind":"move","to":"decided"}`

func TestPlanRoundTripsStrictly(t *testing.T) {
	text := planJSON(sampleTicket, "spam.repeat", `{"kind":"hold","events":["`+sampleEventID+`"]}`, moveDecided)
	testkit.CheckSeeds(t, "FuzzParsePlan", []byte(text))
	plan, err := plans.ParsePlan([]byte(text))
	if err != nil {
		t.Fatalf("ParsePlan: %v", err)
	}
	want := plans.Plan{Ticket: sampleTicket, Why: "spam.repeat", Steps: []plans.Step{
		{Kind: plans.KindHold, Events: []string{sampleEventID}}, {Kind: plans.KindMove, To: cases.Decided}}}
	if !reflect.DeepEqual(plan, want) {
		t.Errorf("ParsePlan = %+v, want %+v", plan, want)
	}
	written, err := json.Marshal(plan)
	if err != nil || string(written) != text {
		t.Errorf("Marshal = %s, %v; want %s", written, err, text)
	}
	var decoded plans.Plan
	if err := json.Unmarshal(written, &decoded); err != nil || !reflect.DeepEqual(decoded, plan) {
		t.Errorf("Unmarshal = %+v, %v; want %+v", decoded, err, plan)
	}
}

func TestPlanRefusals(t *testing.T) {
	hold := `{"kind":"hold","events":["` + sampleEventID + `"]}`
	tests := []struct {
		name string
		json string
		want strict.Errors
	}{
		{"no ticket", `{"why":"spam","steps":[` + moveDecided + `]}`,
			strict.Errors{{Path: "$.ticket", Problem: plans.NoValue}}},
		{"a ticket as typed", planJSON("r-7k2m-9qxd-4hta", "spam", moveDecided),
			strict.Errors{{Path: "$.ticket", Problem: cases.NotATicketNumber}}},
		{"no reason", `{"ticket":"` + sampleTicket + `","steps":[` + moveDecided + `]}`,
			strict.Errors{{Path: "$.why", Problem: plans.NoValue}}},
		{"a reason the ban list can't write", planJSON(sampleTicket, "Spam Repeat", moveDecided),
			strict.Errors{{Path: "$.why", Problem: plans.BadWhy}}},
		{"no steps", planJSON(sampleTicket, "spam"), strict.Errors{{Path: "$.steps", Problem: plans.NoValue}}},
		{"a move before the last step", planJSON(sampleTicket, "spam", moveDecided, hold),
			strict.Errors{{Path: "$.steps[0]", Problem: plans.MoveNotLast}}},
		{"a step it refuses, at its path", planJSON(sampleTicket, "spam", `{"kind":"hold","events":["x"]}`),
			strict.Errors{{Path: "$.steps[0].events[0]", Problem: plans.NotHex}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParsePlan", []byte(test.json))
			plan, err := plans.ParsePlan([]byte(test.json))
			var got strict.Errors
			if !errors.As(err, &got) || !reflect.DeepEqual(got, test.want) {
				t.Errorf("ParsePlan = %+v, %v; want %v", plan, err, test.want)
			}
		})
	}
}

func TestAPlanParsePlanRefusesIsNotWritten(t *testing.T) {
	plan := plans.Plan{Ticket: sampleTicket, Why: "spam", Steps: []plans.Step{{Kind: plans.KindHold}}}
	data, err := json.Marshal(plan)
	var got strict.Errors
	want := strict.Errors{{Path: "$.steps[0].events", Problem: plans.NoValue}}
	if !errors.As(err, &got) || !reflect.DeepEqual(got, want) {
		t.Errorf("Marshal = %s, %v; want %v", data, err, want)
	}
}

// planners are a plan of each kind over held, approved and the photos, which a test may change once they're planned.
func planners(held, approved []string, photos []plans.Photo) map[string]interface {
	Plan(plans.Instance) (plans.Plan, error)
} {
	return map[string]interface {
		Plan(plans.Instance) (plans.Plan, error)
	}{
		"takedown": plans.Takedown{Case: reportCase(cases.Subject{Type: cases.SubjectAddress, Value: sampleAddress},
			true), Photos: photos, Held: held},
		"hold":     plans.Hold{Case: heldCase(false), Events: held, Photos: photos},
		"approval": plans.Approval{Case: heldCase(false), Events: approved, Photos: photos},
	}
}

func TestAPlanSharesNoListWithWhatItWasGiven(t *testing.T) {
	held, approved, given := []string{sampleEventID}, []string{sampleEventID}, photos()
	for name, planner := range planners(held, approved, given) {
		t.Run(name, func(t *testing.T) {
			plan, err := planner.Plan(fullInstance())
			if err != nil {
				t.Fatalf("Plan: %v", err)
			}
			before, _ := json.Marshal(plan)
			held[0], approved[0], given[0].URLs[0] = otherBlob, otherBlob, otherURL
			defer func() { held[0], approved[0], given[0].URLs[0] = sampleEventID, sampleEventID, sampleURL }()
			if after, _ := json.Marshal(plan); string(after) != string(before) {
				t.Errorf("changing what it was given changed the plan:\n got %s\nwant %s", after, before)
			}
		})
	}
}

func TestAStepSharesNoListWithAnotherStep(t *testing.T) {
	for name, planner := range planners([]string{sampleEventID}, []string{sampleEventID}, photos()) {
		t.Run(name, func(t *testing.T) {
			plan, err := planner.Plan(fullInstance())
			if err != nil {
				t.Fatalf("Plan: %v", err)
			}
			for index, step := range plan.Steps {
				for _, values := range [][]string{step.Events, step.Addresses, step.Keys, step.Blobs, step.URLs} {
					if len(values) == 0 {
						continue
					}
					others := func() string {
						rest := slices.Delete(slices.Clone(plan.Steps), index, index+1)
						written, _ := json.Marshal(rest)
						return string(written)
					}
					before, kept := others(), values[0]
					values[0] = otherBlob
					if after := others(); after != before {
						t.Errorf("changing step %d's list changed another step's:\n got %s\nwant %s", index, after,
							before)
					}
					values[0] = kept
				}
			}
		})
	}
}
