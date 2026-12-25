package shape_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

func TestKindsTakesOnlyTheListedKinds(t *testing.T) {
	const kinds = `{"rule": "kinds", "options": {"accept": [1059, 21059, 5],
		"words": "kind {kind} isn't taken by the example relay"}}`
	const renamed = `{"rule": "kinds", "options": {"id": "kinds-private", "accept": [1059]}}`
	tests := []struct {
		name  string
		refs  bool
		rule  string
		kind  nostr.Kind
		wants string // the chain's answer, empty for an acceptance
	}{
		{"a listed kind", true, kinds, 1059, ""},
		{"another listed kind", true, kinds, 5, ""},
		{"an unlisted kind, in the words exactly as configured, with the rule", true, kinds, 1,
			"blocked: kind 1 isn't taken by the example relay [kinds]"},
		{"an unlisted kind, without rule references", false, kinds, 30402,
			"blocked: kind 30402 isn't taken by the example relay"},
		{"kind 0, unlisted", false, kinds, 0, "blocked: kind 0 isn't taken by the example relay"},
		{"the largest kind, unlisted", false, kinds, 65535, "blocked: kind 65535 isn't taken by the example relay"},
		{"the words by default", true, renamed, 7, "blocked: kind 7 is not accepted by this relay [kinds-private]"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c := built(t, test.refs, test.rule)
			event := nostr.Event{CreatedAt: now.Unix(), Kind: test.kind, Content: "hello"}
			if got := answer(c, event, now); got != test.wants {
				t.Errorf("answered %q, want %q", got, test.wants)
			}
		})
	}
}

func TestKindsRefusesOptions(t *testing.T) {
	tests := []struct {
		name  string
		rule  string
		wants []string
	}{
		{"no kinds", `{"rule": "kinds", "options": {"accept": []}}`,
			[]string{"$.rules[0].options.accept: no kinds"}},
		{"no options", `{"rule": "kinds"}`, []string{"$.rules[0].options.accept: no kinds"}},
		{"kinds outside 0 to 65,535, and one given twice",
			`{"rule": "kinds", "options": {"accept": [1, 65536, -1, 1]}}`, []string{
				"$.rules[0].options.accept[1]: a kind outside 0 to 65,535",
				"$.rules[0].options.accept[2]: a kind outside 0 to 65,535",
				"$.rules[0].options.accept[3]: a kind the rule lists twice",
			}},
		{"words that end as a rule's brackets do, once the kind is in them",
			`{"rule": "kinds", "options": {"accept": [1], "words": "not taken [{kind}]"}}`,
			[]string{"$.rules[0].options.words: words that aren't one line a client reads as a reason's"}},
		{"words whose kind reads as a retry",
			`{"rule": "kinds", "options": {"accept": [1], "words": "not taken [kinds retry={kind}]"}}`,
			[]string{"$.rules[0].options.words: words that aren't one line a client reads as a reason's"}},
		{"words on two lines", `{"rule": "kinds", "options": {"accept": [1], "words": "not\ntaken"}}`,
			[]string{"$.rules[0].options.words: words that aren't one line a client reads as a reason's"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			checkRefusals(t, nil, test.wants, test.rule)
		})
	}
}
