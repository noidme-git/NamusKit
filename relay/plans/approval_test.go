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

// heldCase is a report whose subject was held while it was looked at.
func heldCase(reporter bool) cases.Case {
	return reportCase(cases.Subject{Type: cases.SubjectEvent, Value: sampleEventID}, reporter)
}

func TestApprovalPlan(t *testing.T) {
	ticket := reportTicket()
	plan, err := plans.Approval{Case: heldCase(true), Events: []string{sampleEventID}, Author: sampleKey}.
		Plan(fullInstance())
	if err != nil {
		t.Fatalf("Plan: %v", err)
	}
	want := planJSON(ticket, "spam.repeat",
		`{"kind":"undeny","bans":[{"type":"held","value":"`+sampleEventID+`"}]}`,
		`{"kind":"import","events":`+list(sampleEventID)+`}`,
		`{"kind":"release","events":`+list(sampleEventID)+`}`,
		`{"kind":"unlabel","label":"held","namespace":"`+sampleSpace+`","events":`+list(sampleEventID)+`}`,
		`{"kind":"notify-author","outcome":"approved","keys":`+list(sampleKey)+`}`,
		`{"kind":"notify-reporter","outcome":"approved"}`,
		moveDecided)
	written, err := json.Marshal(plan)
	if err != nil || string(written) != want {
		t.Errorf("Plan:\n got %s, %v\nwant %s", written, err, want)
	}
}

func TestAnApprovalImportsTheHeldEventsBeforeTheHoldStoreLetsThemGo(t *testing.T) {
	plan, err := plans.Approval{Case: heldCase(false), Events: []string{sampleEventID, otherBlob}}.
		Plan(fullInstance())
	if err != nil {
		t.Fatalf("Plan: %v", err)
	}
	kinds := make([]plans.Kind, len(plan.Steps))
	for index, step := range plan.Steps {
		kinds[index] = step.Kind
	}
	undeny, imported, released := slices.Index(kinds, plans.KindUndeny), slices.Index(kinds, plans.KindImport),
		slices.Index(kinds, plans.KindRelease)
	if undeny < 0 || imported < 0 || released < 0 || !(undeny < imported && imported < released) {
		t.Fatalf("kinds = %v; want the hold lifted, then the held events imported, then released", kinds)
	}
	for _, at := range []int{imported, released} {
		if got := plan.Steps[at].Events; !slices.Equal(got, []string{sampleEventID, otherBlob}) {
			t.Errorf("%s names %v; want the held events, by ID, which the hold store keeps byte for byte",
				plan.Steps[at].Kind, got)
		}
	}
}

func TestAnApprovalPublishesNoLabel(t *testing.T) {
	approval := plans.Approval{Case: heldCase(true), Events: []string{sampleEventID}, Author: sampleKey}
	tests := []struct {
		name    string
		labels  plans.Labels
		unlabel bool
	}{
		{"an instance that labels holds", plans.Labels{Namespace: sampleSpace, Holds: true}, true},
		{"an instance that labels only what it removes", plans.Labels{Namespace: sampleSpace}, false},
		{"an instance that labels nothing", plans.Labels{}, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			in := fullInstance()
			in.Labels = test.labels
			plan, err := approval.Plan(in)
			if err != nil {
				t.Fatalf("Plan: %v", err)
			}
			unlabels := 0
			for _, step := range plan.Steps {
				switch step.Kind {
				case plans.KindLabel:
					t.Errorf("step %+v: an approval in held mode publishes no label", step)
				case plans.KindUnlabel:
					unlabels++
					if step.Label != plans.LabelHeld || !slices.Equal(step.Events, approval.Events) {
						t.Errorf("step %+v; want the held label withdrawn from the held events", step)
					}
				}
			}
			if want := map[bool]int{true: 1, false: 0}[test.unlabel]; unlabels != want {
				t.Errorf("%d unlabel steps, want %d", unlabels, want)
			}
		})
	}
}

func TestHoldPlan(t *testing.T) {
	ticket := reportTicket()
	plan, err := plans.Hold{Case: heldCase(true), Events: []string{sampleEventID}}.Plan(fullInstance())
	if err != nil {
		t.Fatalf("Plan: %v", err)
	}
	want := planJSON(ticket, "spam.repeat",
		`{"kind":"deny","bans":[{"type":"held","value":"`+sampleEventID+`"}]}`,
		`{"kind":"hold","events":`+list(sampleEventID)+`}`,
		`{"kind":"delete-events","events":`+list(sampleEventID)+`}`,
		`{"kind":"label","label":"held","namespace":"`+sampleSpace+`","events":`+list(sampleEventID)+`}`,
		`{"kind":"move","to":"held"}`)
	written, err := json.Marshal(plan)
	if err != nil || string(written) != want {
		t.Errorf("Plan:\n got %s, %v\nwant %s", written, err, want)
	}
}

func TestAnApprovalUndoesItsHold(t *testing.T) {
	held := []string{sampleEventID}
	hold, err := plans.Hold{Case: heldCase(false), Events: held}.Plan(fullInstance())
	if err != nil {
		t.Fatalf("Hold: %v", err)
	}
	approval, err := plans.Approval{Case: heldCase(false), Events: held}.Plan(fullInstance())
	if err != nil {
		t.Fatalf("Approval: %v", err)
	}
	undoneBy := map[plans.Kind]plans.Kind{plans.KindDeny: plans.KindUndeny, plans.KindHold: plans.KindRelease,
		plans.KindDeleteEvents: plans.KindImport, plans.KindLabel: plans.KindUnlabel}
	for _, step := range hold.Steps {
		if step.Kind == plans.KindMove {
			continue
		}
		undo, isUndone := undoneBy[step.Kind]
		at := slices.IndexFunc(approval.Steps, func(s plans.Step) bool { return s.Kind == undo })
		if !isUndone || at < 0 {
			t.Errorf("the hold's %s step is undone by no step of the approval's", step.Kind)
			continue
		}
		undone := approval.Steps[at]
		if !reflect.DeepEqual(undone.Events, step.Events) || !reflect.DeepEqual(undone.Bans, step.Bans) ||
			undone.Label != step.Label || undone.Namespace != step.Namespace {
			t.Errorf("the hold's %+v is undone by %+v, which names something else", step, undone)
		}
	}
}

func TestAHoldOrAnApprovalNeedsTheHoldStore(t *testing.T) {
	in := fullInstance()
	in.Modules = slices.DeleteFunc(in.Modules, func(m plans.Module) bool { return m == plans.ModulePolicy })
	held := []string{sampleEventID}
	if plan, err := (plans.Hold{Case: heldCase(false), Events: held}).Plan(in); !errors.Is(err, plans.ErrNoHoldStore) {
		t.Errorf("Hold = %+v, %v; want %v: with no hold store, its deletion would lose the events", plan, err,
			plans.ErrNoHoldStore)
	}
	if plan, err := (plans.Approval{Case: heldCase(false), Events: held}).Plan(in); !errors.Is(err, plans.ErrNoHoldStore) {
		t.Errorf("Approval = %+v, %v; want %v", plan, err, plans.ErrNoHoldStore)
	}
}

func TestHoldAndApprovalRefusals(t *testing.T) {
	tests := []struct {
		name    string
		planner interface {
			Plan(plans.Instance) (plans.Plan, error)
		}
		want error
	}{
		{"a hold of no events", plans.Hold{Case: heldCase(false)}, plans.ErrNoEvents},
		{"an approval of no events", plans.Approval{Case: heldCase(false)}, plans.ErrNoEvents},
		{"a held ID that isn't one", plans.Hold{Case: heldCase(false), Events: []string{"x"}}, plans.ErrValue},
		{"an approved ID that isn't one", plans.Approval{Case: heldCase(false), Events: []string{"x"}},
			plans.ErrValue},
		{"an author who isn't a key", plans.Approval{Case: heldCase(false), Events: []string{sampleEventID},
			Author: "alice"}, plans.ErrAuthor},
		{"a case with no ID", plans.Hold{Case: cases.Case{Reason: "spam"}, Events: []string{sampleEventID}},
			plans.ErrNoID},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			plan, err := test.planner.Plan(fullInstance())
			if !errors.Is(err, test.want) {
				t.Errorf("Plan = %+v, %v; want %v", plan, err, test.want)
			}
		})
	}
}

func TestPublicLabelsSayOnlyRemovedHeldOrWarning(t *testing.T) {
	for _, label := range []string{"approved", "spam.repeat", "Removed", ""} {
		raw := `{"kind":"label","label":"` + label + `","namespace":"` + sampleSpace + `","events":` +
			list(sampleEventID) + `}`
		testkit.CheckSeeds(t, "FuzzParseStep", []byte(raw))
		_, err := plans.ParseStep([]byte(raw))
		var refusals strict.Errors
		if !errors.As(err, &refusals) || len(refusals) != 1 || refusals[0].Path != "$.label" ||
			refusals[0].Problem != plans.BadLabel && !(label == "" && refusals[0].Problem == plans.NoValue) {
			t.Errorf("ParseStep(label %q) = %v; want it refused at $.label", label, err)
		}
	}
	reason := "fraud.photos"
	reported := reportCase(cases.Subject{Type: cases.SubjectAddress, Value: sampleAddress}, true)
	reported.Reason = reason
	takedown, err := plans.Takedown{Case: reported, Photos: photos(), Held: []string{sampleEventID}}.
		Plan(fullInstance())
	if err != nil {
		t.Fatal(err)
	}
	hold, err := plans.Hold{Case: reported, Events: []string{sampleEventID}}.Plan(fullInstance())
	if err != nil {
		t.Fatal(err)
	}
	labelled := 0
	for _, step := range slices.Concat(takedown.Steps, hold.Steps) {
		if step.Kind != plans.KindLabel && step.Kind != plans.KindUnlabel {
			continue
		}
		labelled++
		written, err := json.Marshal(step)
		if err != nil || strings.Contains(string(written), reason) {
			t.Errorf("label step %s, %v: a public label never carries the decision's reason", written, err)
		}
		if step.Label != plans.LabelRemoved && step.Label != plans.LabelHeld {
			t.Errorf("label step %+v; want removed or held", step)
		}
	}
	if labelled != 3 {
		t.Errorf("%d label steps, want 3: the takedown's unlabel held and label removed, and the hold's label held",
			labelled)
	}
}
