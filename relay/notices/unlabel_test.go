package notices_test

import (
	"encoding/json"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/notices"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// labelled is the label step publishes, signed by signer an hour before at.
func labelled(t *testing.T, signer nostr.Signer, step plans.Step) nostr.Event {
	t.Helper()
	step.Kind = plans.KindLabel
	label, err := notices.Label(t.Context(), signer, step, at.Add(-time.Hour))
	if err != nil {
		t.Fatal(err)
	}
	return label
}

// TestUnlabelDeletesTheOperatorsLabelsTheStepWithdraws: Unlabel deletes (NIP-09), by the operator's key, each of the
// labels given that is the operator's, of the step's word in its namespace, on one of what the step names, and says
// nothing of why; it leaves every other label, and gives no deletion when none is one the step withdraws.
func TestUnlabelDeletesTheOperatorsLabelsTheStepWithdraws(t *testing.T) {
	operator, someone := nostrtest.NewSigner("operator"), nostrtest.NewSigner("someone")
	held := plans.Step{Label: plans.LabelHeld, Namespace: namespace, Events: []string{heldOne, heldTwo}}
	heldLabel := labelled(t, operator, held)
	onlyTwo := labelled(t, operator, plans.Step{Label: plans.LabelHeld, Namespace: namespace,
		Events: []string{heldTwo}})
	removed := labelled(t, operator, plans.Step{Label: plans.LabelRemoved, Namespace: namespace,
		Events: []string{heldOne}})
	elsewhere := labelled(t, operator, plans.Step{Label: plans.LabelHeld, Namespace: "example.other",
		Events: []string{heldOne}})
	others := labelled(t, someone, held)
	onAddress := labelled(t, operator, plans.Step{Label: plans.LabelWarning, Namespace: namespace,
		Addresses: []string{address}})
	tests := []struct {
		name      string
		step      plans.Step
		labels    []nostr.Event
		withdrawn []nostr.Event // nil for no deletion
	}{
		{"the hold's label, by the held events", plans.Step{Kind: plans.KindUnlabel, Label: plans.LabelHeld,
			Namespace: namespace, Events: []string{heldOne}},
			[]nostr.Event{heldLabel, onlyTwo, removed, elsewhere, others},
			[]nostr.Event{heldLabel}},
		{"every label of the word on what it names", plans.Step{Kind: plans.KindUnlabel, Label: plans.LabelHeld,
			Namespace: namespace, Events: []string{heldOne, heldTwo}},
			[]nostr.Event{heldLabel, onlyTwo, removed, elsewhere, others},
			[]nostr.Event{heldLabel, onlyTwo}},
		{"a warning on an address", plans.Step{Kind: plans.KindUnlabel, Label: plans.LabelWarning,
			Namespace: namespace, Addresses: []string{address}},
			[]nostr.Event{heldLabel, onAddress},
			[]nostr.Event{onAddress}},
		{"none of the labels", plans.Step{Kind: plans.KindUnlabel, Label: plans.LabelRemoved,
			Namespace: namespace, Keys: []string{sellerKey}},
			[]nostr.Event{heldLabel, removed, onAddress},
			nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			deletion, found, err := notices.Unlabel(t.Context(), operator, test.step, test.labels, at)
			if err != nil {
				t.Fatal(err)
			}
			if found != (test.withdrawn != nil) {
				t.Fatalf("Unlabel found a label to withdraw: %v, want %v", found, test.withdrawn != nil)
			}
			if !found {
				return
			}
			raw, err := json.Marshal(deletion)
			if err != nil {
				t.Fatal(err)
			}
			if parsed, err := nostr.ParseEvent(raw); err != nil || parsed.Verify() != nil {
				t.Fatalf("the deletion isn't an event a relay keeps: %v", err)
			}
			if deletion.Kind != 5 || deletion.PubKey != operator.PublicKey() || deletion.CreatedAt != at.Unix() ||
				deletion.Content != "" {
				t.Errorf("deletion: kind %d by %s at %d, content %q; want a deletion (5) by the operator at %d, "+
					"saying nothing", deletion.Kind, deletion.PubKey, deletion.CreatedAt, deletion.Content, at.Unix())
			}
			want := [][]string{}
			for _, label := range test.withdrawn {
				want = append(want, []string{"e", label.ID})
			}
			want = append(want, []string{"k", "1985"})
			if !slices.EqualFunc(deletion.Tags, want, slices.Equal) {
				t.Errorf("tags %v\nwant %v", deletion.Tags, want)
			}
		})
	}
}

func TestUnlabelRefusals(t *testing.T) {
	operator := nostrtest.NewSigner("operator")
	withdrawal := plans.Step{Kind: plans.KindUnlabel, Label: plans.LabelHeld, Namespace: namespace,
		Events: []string{heldOne}}
	label := labelled(t, operator, withdrawal)
	changed := func(change func(*plans.Step)) plans.Step {
		step := withdrawal
		change(&step)
		return step
	}
	tests := []struct {
		name   string
		signer nostr.Signer
		step   plans.Step
		at     time.Time
		want   error
	}{
		{"a step that publishes a label", operator, changed(func(s *plans.Step) { s.Kind = plans.KindLabel }), at,
			notices.ErrUnlabel},
		{"a reason as a label's word", operator, changed(func(s *plans.Step) { s.Label = "spam" }), at,
			notices.ErrUnlabel},
		{"no namespace", operator, changed(func(s *plans.Step) { s.Namespace = "" }), at, notices.ErrUnlabel},
		{"nothing named", operator, changed(func(s *plans.Step) { s.Events = nil }), at, notices.ErrUnlabel},
		{"no time", operator, withdrawal, time.Time{}, notices.ErrTime},
		{"no signer", nil, withdrawal, at, notices.ErrSigner},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, _, err := notices.Unlabel(t.Context(), test.signer, test.step, []nostr.Event{label},
				test.at); !errors.Is(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}
