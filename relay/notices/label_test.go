package notices_test

import (
	"encoding/json"
	"errors"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/notices"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// The namespace, address and IDs the label tests use, made up for them.
const namespace = "example.moderation"

var (
	sellerKey = "a7" + strings.Repeat("0", 62)
	address   = "30402:" + sellerKey + ":bike-42"
	heldOne   = "b1" + strings.Repeat("0", 62)
	heldTwo   = "b2" + strings.Repeat("0", 62)
)

func TestNoLabelCarriesAReason(t *testing.T) {
	operator := nostrtest.NewSigner("operator")
	tests := []struct {
		name string
		step plans.Step
		tags [][]string
	}{
		{"a removal, on the address of what was removed", plans.Step{Kind: plans.KindLabel,
			Label: plans.LabelRemoved, Namespace: namespace, Addresses: []string{address}},
			[][]string{{"L", namespace}, {"l", "removed", namespace}, {"a", address}}},
		{"a hold, by the held events' IDs alone, which only their author knows", plans.Step{Kind: plans.KindLabel,
			Label: plans.LabelHeld, Namespace: namespace, Events: []string{heldOne, heldTwo}},
			[][]string{{"L", namespace}, {"l", "held", namespace}, {"e", heldOne}, {"e", heldTwo}}},
		{"a warning, on an event, its address and its author", plans.Step{Kind: plans.KindLabel,
			Label: plans.LabelWarning, Namespace: namespace, Events: []string{heldOne}, Addresses: []string{address},
			Keys: []string{sellerKey}},
			[][]string{{"L", namespace}, {"l", "warning", namespace}, {"e", heldOne}, {"a", address},
				{"p", sellerKey}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			label, err := notices.Label(t.Context(), operator, test.step, at)
			if err != nil {
				t.Fatal(err)
			}
			raw, err := json.Marshal(label)
			if err != nil {
				t.Fatal(err)
			}
			if parsed, err := nostr.ParseEvent(raw); err != nil || parsed.Verify() != nil {
				t.Fatalf("the label isn't an event a relay keeps: %v", err)
			}
			if label.Kind != 1985 || label.PubKey != operator.PublicKey() || label.CreatedAt != at.Unix() {
				t.Errorf("label: kind %d by %s at %d; want a label (1985) by the operator at %d", label.Kind,
					label.PubKey, label.CreatedAt, at.Unix())
			}
			if label.Content != "" || label.TagValues("reason") != nil {
				t.Errorf("label: content %q, reasons %v; a public label never says why", label.Content,
					label.TagValues("reason"))
			}
			if !slices.EqualFunc(label.Tags, test.tags, slices.Equal) {
				t.Errorf("tags %v\nwant %v", label.Tags, test.tags)
			}
		})
	}
}

func TestLabelRefusals(t *testing.T) {
	operator := nostrtest.NewSigner("operator")
	removal := plans.Step{Kind: plans.KindLabel, Label: plans.LabelRemoved, Namespace: namespace,
		Addresses: []string{address}}
	changed := func(change func(*plans.Step)) plans.Step {
		step := removal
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
		{"a step that withdraws a label", operator, changed(func(s *plans.Step) { s.Kind = plans.KindUnlabel }), at,
			notices.ErrLabel},
		{"a step that tells an author", operator, plans.Step{Kind: plans.KindNotifyAuthor,
			Outcome: plans.OutcomeRemoved, Keys: []string{sellerKey}}, at, notices.ErrLabel},
		{"a reason as a label's word", operator, changed(func(s *plans.Step) { s.Label = "spam" }), at,
			notices.ErrLabel},
		{"no namespace", operator, changed(func(s *plans.Step) { s.Namespace = "" }), at, notices.ErrLabel},
		{"nothing labelled", operator, changed(func(s *plans.Step) { s.Addresses = nil }), at, notices.ErrLabel},
		{"no time", operator, removal, time.Time{}, notices.ErrTime},
		{"no signer", nil, removal, at, notices.ErrSigner},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := notices.Label(t.Context(), test.signer, test.step, test.at); !errors.Is(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}
