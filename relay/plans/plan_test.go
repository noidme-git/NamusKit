package plans_test

import (
	"encoding/json"
	"errors"
	"reflect"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// planJSON is a plan as a plan is written: its ticket, its reason and its steps, each written as a step is.
func planJSON(ticket, why string, steps ...string) string {
	return `{"ticket":"` + ticket + `","why":"` + why + `","steps":[` + strings.Join(steps, ",") + `]}`
}

// moveDecided is the step a decision's plan ends with.
const moveDecided = `{"kind":"move","to":"decided"}`

func TestPlanRoundTripsStrictly(t *testing.T) {
	text := planJSON(sampleTicket, "spam.repeat", `{"kind":"hold","events":["`+sampleEventID+`"]}`, moveDecided)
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
