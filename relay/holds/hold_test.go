package holds_test

import (
	"encoding/json"
	"errors"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/holds"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// Hash fixtures, never material: the SHA-256 of no bytes and of "abc", standing for the photos a held listing
// names, and the links a cache serves them at.
const (
	photoHash      = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
	otherPhotoHash = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
	photoURL       = "https://cdn.example.org/" + photoHash + ".jpg"
	otherPhotoURL  = "https://cdn.example.org/" + otherPhotoHash + ".jpg"
	namespace      = "org.example.moderation"
)

// instance runs a write policy with its hold store, a blob server and a cache, and labels what it holds.
func instance() plans.Instance {
	return plans.Instance{Modules: []plans.Module{plans.ModulePolicy, plans.ModuleBlob, plans.ModuleCache},
		Labels: plans.Labels{Namespace: namespace, Holds: true}}
}

// listingPhotos are the photos the held listing names.
func listingPhotos() []plans.Photo {
	return []plans.Photo{{Hash: photoHash, URLs: []string{photoURL}},
		{Hash: otherPhotoHash, URLs: []string{otherPhotoURL}}}
}

// stepsOf is the plan's steps as they're written, one by one.
func stepsOf(t *testing.T, plan plans.Plan) []string {
	t.Helper()
	steps := make([]string, len(plan.Steps))
	for index, step := range plan.Steps {
		written, err := json.Marshal(step)
		if err != nil {
			t.Fatalf("Marshal(%+v): %v", step, err)
		}
		steps[index] = string(written)
	}
	return steps
}

// sameSteps reports the plan's steps that differ from want.
func sameSteps(t *testing.T, plan plans.Plan, want []string) {
	t.Helper()
	got := stepsOf(t, plan)
	if strings.Join(got, "\n") != strings.Join(want, "\n") {
		t.Errorf("steps:\n got %s\nwant %s", strings.Join(got, "\n     "), strings.Join(want, "\n     "))
	}
}

func TestAHoldYieldsItsPlanThroughPlans(t *testing.T) {
	rule := holds.Rule{Name: "hold.crowd", Reporters: 3, Window: day}
	report := reportAbout(listing, "reason.fraud", "class.long", 0, veteran("a"))
	hold, err := rule.Hold(report.Case, []string{listing}, listingPhotos(), instance())
	if err != nil {
		t.Fatalf("Hold: %v", err)
	}
	if hold.Rule != "hold.crowd" || hold.Queue != "" {
		t.Errorf("Hold = rule %q, queue %q; want the rule's name, and the general queue", hold.Rule, hold.Queue)
	}
	if want := cases.TicketNumberOf(report.Case.ID).String(); hold.Plan.Ticket != want || hold.Plan.Why != "reason.fraud" {
		t.Errorf("plan for ticket %q, why %q; want %q, the case's reason", hold.Plan.Ticket, hold.Plan.Why, want)
	}
	sameSteps(t, hold.Plan, []string{
		`{"kind":"deny","bans":[{"type":"held","value":"` + listing + `"}]}`,
		`{"kind":"hold","events":["` + listing + `"]}`,
		`{"kind":"delete-events","events":["` + listing + `"]}`,
		`{"kind":"label","label":"held","namespace":"` + namespace + `","events":["` + listing + `"]}`,
		`{"kind":"move","to":"held"}`,
	})
}

func TestAHoldNeverLapses(t *testing.T) {
	rule := holds.Rule{Name: "hold.short", Classes: []string{"class.short"}, Quarantine: true}
	report := reportAbout(listing, "reason.short", "class.short", 0, anonymous)
	hold, err := rule.Hold(report.Case, []string{listing}, listingPhotos(), instance())
	if err != nil {
		t.Fatalf("Hold: %v", err)
	}
	for _, step := range stepsOf(t, hold.Plan) {
		if strings.Contains(step, `"until"`) {
			t.Errorf("step %s ends; want a hold that lasts until a person decides its case", step)
		}
	}
	for _, step := range hold.Plan.Steps {
		if step.Kind == plans.KindRelease || step.Kind == plans.KindUndeny || step.Kind == plans.KindImport {
			t.Errorf("step %s undoes the hold; only a person's decision does", step.Kind)
		}
	}
}

func TestAHoldIsJournaledWithItsRule(t *testing.T) {
	rule := holds.Rule{Name: "hold.short", Classes: []string{"class.short"}, Queue: "queue.night"}
	report := reportAbout(listing, "reason.short", "class.short", 0, veteran("a"))
	hold, err := rule.Hold(report.Case, []string{listing}, nil, instance())
	if err != nil {
		t.Fatalf("Hold: %v", err)
	}
	written, err := json.Marshal(hold)
	if err != nil {
		t.Fatalf("Marshal: %v", err)
	}
	plan, err := json.Marshal(hold.Plan)
	if err != nil {
		t.Fatalf("Marshal(plan): %v", err)
	}
	if want := `{"rule":"hold.short","queue":"queue.night","plan":` + string(plan) + `}`; string(written) != want {
		t.Errorf("Marshal:\n got %s\nwant %s", written, want)
	}
	var read holds.Hold
	if err := json.Unmarshal(written, &read); err != nil || read.Rule != hold.Rule || read.Queue != hold.Queue ||
		len(read.Plan.Steps) != len(hold.Plan.Steps) {
		t.Errorf("Unmarshal = %+v, %v; want the hold written", read, err)
	}
}

func TestAHoldRefuses(t *testing.T) {
	report := reportAbout(listing, "reason.short", "class.short", 0, veteran("a"))
	noStore := instance()
	noStore.Modules = []plans.Module{plans.ModuleBlob}
	tests := []struct {
		name   string
		rule   holds.Rule
		events []string
		in     plans.Instance
		want   error
	}{
		{"a rule with no name to journal", holds.Rule{}, []string{listing}, instance(), holds.ErrRule},
		{"a rule whose name isn't one", holds.Rule{Name: "Hold"}, []string{listing}, instance(), holds.ErrRule},
		{"nothing to hold", holds.Rule{Name: "hold.short"}, nil, instance(), plans.ErrNoEvents},
		{"an instance with no hold store", holds.Rule{Name: "hold.short"}, []string{listing}, noStore,
			plans.ErrNoHoldStore},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			hold, err := test.rule.Hold(report.Case, test.events, nil, test.in)
			if !errors.Is(err, test.want) {
				t.Errorf("Hold = %+v, %v; want %v", hold, err, test.want)
			}
		})
	}
}
