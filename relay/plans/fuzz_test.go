package plans_test

import (
	"encoding/json"
	"reflect"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// FuzzParsePlan reads any document as a plan and holds ParsePlan to what it promises: a refusal within strict's
// bounds (testkit.CheckRefusal), and the zero Plan with it; and a plan it takes, which MarshalJSON writes, as one JSON
// value with no key twice, that ParsePlan reads back as the same plan and writes again the same. Its seeds hold a
// plan with a step of every kind, and every plan a unit table reads.
func FuzzParsePlan(f *testing.F) {
	var steps []string
	for _, sample := range stepsByKind() {
		if sample.kind != plans.KindMove {
			steps = append(steps, sample.json)
		}
	}
	testkit.CheckSeeds(f, f.Name(), []byte(planJSON(sampleTicket, "spam.repeat", append(steps, moveDecided)...)))
	f.Fuzz(func(t *testing.T, raw []byte) {
		plan, err := plans.ParsePlan(raw)
		testkit.CheckRefusal(t, err)
		if err != nil {
			if !reflect.DeepEqual(plan, plans.Plan{}) {
				t.Errorf("refused a plan, giving %+v", plan)
			}
			return
		}
		for _, step := range plan.Steps {
			checkKind(t, step)
		}
		checkWrittenBack(t, plan, func(written []byte) (any, error) { return plans.ParsePlan(written) })
	})
}

// FuzzParseStep reads any document as a step and holds ParseStep to what it promises: a refusal within strict's
// bounds, and the zero Step with it; and a step it takes, of a kind Kinds gives, which MarshalJSON writes, as one
// JSON value with no key twice, that ParseStep reads back as the same step and writes again the same. Its seeds hold
// a step of every kind, and every step a unit table reads.
func FuzzParseStep(f *testing.F) {
	for _, sample := range stepsByKind() {
		testkit.CheckSeeds(f, f.Name(), []byte(sample.json))
	}
	f.Fuzz(func(t *testing.T, raw []byte) {
		step, err := plans.ParseStep(raw)
		testkit.CheckRefusal(t, err)
		if err != nil {
			if !reflect.DeepEqual(step, plans.Step{}) {
				t.Errorf("refused a step, giving %+v", step)
			}
			return
		}
		checkKind(t, step)
		checkWrittenBack(t, step, func(written []byte) (any, error) { return plans.ParseStep(written) })
	})
}

// checkKind checks that a step a reader took is of a kind Kinds gives.
func checkKind(t *testing.T, step plans.Step) {
	t.Helper()
	if !slices.Contains(plans.Kinds(), step.Kind) {
		t.Errorf("took a step of the kind %q", step.Kind)
	}
}

// checkWrittenBack checks a value a reader took: its JSON, as MarshalJSON writes it, is one JSON value with no key
// twice, as encoding/json's tokens show it, which parse reads back as the same value, and which writes again the same.
func checkWrittenBack(t *testing.T, taken any, parse func([]byte) (any, error)) {
	t.Helper()
	written, err := json.Marshal(taken)
	if err != nil {
		t.Fatalf("took %+v, which Marshal refuses: %v", taken, err)
	}
	if read := testkit.ReadJSON(written); !read.IsOneValue || read.HasDuplicateKey {
		t.Errorf("took %+v, written as %s, which isn't one JSON value with no key twice", taken, written)
	}
	again, err := parse(written)
	if err != nil || !reflect.DeepEqual(again, taken) {
		t.Fatalf("took %+v; written as %s, it reads back as %+v, %v", taken, written, again, err)
	}
	if twice, err := json.Marshal(again); err != nil || string(twice) != string(written) {
		t.Errorf("written as %s, then as %s, %v", written, twice, err)
	}
}
