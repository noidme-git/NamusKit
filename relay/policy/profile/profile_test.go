package profile_test

import (
	"errors"
	"os"
	"slices"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// trace records, in order, the checks of the test rules.
type trace struct {
	checks []string
}

// note is a test rule: it records each check, and answers as its options say.
type note struct {
	id, answer, words string
	trace             *trace
}

func (n note) ID() string {
	return n.id
}

func (n note) Check(policy.Input, policy.Facts) (policy.Verdict, bool) {
	n.trace.checks = append(n.trace.checks, n.id)
	switch n.answer {
	case "refuse":
		return policy.Verdict{Action: policy.Reject,
			Reason: nostr.Reason{Code: nostr.CodeBlocked, Words: n.words, Rule: n.id}}, true
	case "hold":
		return policy.Verdict{Action: policy.Hold,
			Reason: nostr.Reason{Code: nostr.CodeRestricted, Words: policy.DefaultHeldWords, Rule: "hold." + n.id}}, true
	case "panic":
		panic("broken")
	}
	return policy.Verdict{}, false
}

// noteOptions are a note's options, as a profile gives them.
type noteOptions struct {
	ID     string     `json:"id"`
	Answer string     `json:"answer"`
	Words  config.Ref `json:"words"`
}

// registry registers the test rules, recording into t: "note", which its options describe, and "count", which says
// nothing and takes a limit.
func registry(t *trace) *profile.Registry {
	var r profile.Registry
	r.Add("note", func(o *profile.Options) policy.Rule {
		var options noteOptions
		if !o.Decode(&options) {
			return nil
		}
		made := note{id: options.ID, answer: options.Answer, words: "refused", trace: t}
		if options.Words != (config.Ref{}) {
			found, isFound := o.Reference("$.words", options.Words)
			if !isFound {
				return nil
			}
			made.words = strings.TrimSuffix(string(found.Data), "\n")
			if found.Set != "" {
				made.words = found.Values[0]
			}
		}
		return made
	})
	r.Add("count", func(o *profile.Options) policy.Rule {
		var options struct {
			Limit int `json:"limit"`
		}
		if !o.Decode(&options) {
			return nil
		}
		return note{id: "count", trace: t}
	})
	return &r
}

func TestGoldenProfiles(t *testing.T) {
	tests := []struct {
		file    string
		answer  string
		checked []string
	}{
		{"order.json", "", []string{"third", "first", "count", "second"}},
		{"answers.json", "blocked: not on this relay [named]", []string{"listed", "named"}},
		{"lists.json", "blocked: not by this relay", []string{"from-file"}},
		{"failure.json", "error: try again later [broken]", []string{"broken"}},
		{"holds.json", "restricted: waiting for a moderator [hold.first]", []string{"first", "second"}},
	}
	golden := os.DirFS("testdata/golden")
	for _, test := range tests {
		t.Run(test.file, func(t *testing.T) {
			var checks trace
			loaded, err := profile.Load(golden, test.file)
			if err != nil {
				t.Fatal(err)
			}
			c, err := profile.Build(loaded, profile.Deps{Rules: registry(&checks)})
			if err != nil {
				t.Fatal(err)
			}
			if got := c.Decide(policy.Input{}, &policytest.Facts{}); got.String() != test.answer {
				t.Errorf("answered %q, want %q", got.String(), test.answer)
			}
			if !slices.Equal(checks.checks, test.checked) {
				t.Errorf("checked %q, want %q, the profile's order", checks.checks, test.checked)
			}
		})
	}
}

// faulty registers the test rules, and the faulty ones: "keyed", which names a secret; "unmade", which makes no rule
// and says nothing of why; "panicking", which panics as it reads its options; and "capital", whose ID isn't a rule's
// name.
func faulty() *profile.Registry {
	r := registry(&trace{})
	r.Add("keyed", func(o *profile.Options) policy.Rule {
		var options struct {
			Key config.Secret `json:"key"`
		}
		if !o.Decode(&options) {
			return nil
		}
		if !o.Secret("$.key", options.Key) {
			return nil
		}
		return note{id: "keyed"}
	})
	r.Add("worded", func(o *profile.Options) policy.Rule {
		var options struct {
			Words string `json:"words"`
		}
		if !o.Decode(&options) || !o.Words("$.words", options.Words) {
			return nil
		}
		return note{id: "worded", answer: "refuse", words: options.Words}
	})
	r.Add("unmade", func(*profile.Options) policy.Rule { return nil })
	r.Add("panicking", func(*profile.Options) policy.Rule { panic("cannot read these options") })
	r.Add("capital", func(*profile.Options) policy.Rule { return note{id: "Capital"} })
	return r
}

// build loads the profile text as p.json beside a list file, and builds it with the faulty registry and one secret.
// FuzzBuild's seeds hold each profile it refuses.
func build(t *testing.T, text string) (*chain.Chain, error) {
	t.Helper()
	built, err := loadAndBuild([]byte(text))
	if err != nil {
		testkit.CheckSeeds(t, "FuzzBuild", []byte(text))
	}
	return built, err
}

// loadAndBuild loads text as p.json beside a list file, and builds it with the faulty registry and one secret.
func loadAndBuild(text []byte) (*chain.Chain, error) {
	fsys := fstest.MapFS{
		"p.json":          {Data: text},
		"lists/words.txt": {Data: []byte("no\n")},
	}
	loaded, err := profile.Load(fsys, "p.json")
	if err != nil {
		return nil, err
	}
	return profile.Build(loaded, profile.Deps{Rules: faulty(), Secrets: map[string]string{"pepper": "/keys/pepper"}})
}

func TestBuildGivesEveryFaultAtOnce(t *testing.T) {
	text := `{
	  "v": 1,
	  "reasons": {"failed": "it failed"},
	  "sets": {"refusal": ["no"]},
	  "rules": [
	    {"rule": "notes", "options": {"id": "a"}},
	    {"rule": "note", "options": {"id": "b", "anwser": "refuse"}},
	    {"rule": "note", "options": {"id": "c", "answer": "refuse", "words": "@refusals"}},
	    {"rule": "note", "options": {"id": "d"}},
	    {"rule": "note", "options": {"id": "d"}}
	  ]
	}`
	want := strict.Errors{
		{Path: "$.rules[0].rule", Problem: profile.UnknownRule},
		{Path: "$.rules[1].options.anwser", Problem: strict.UnknownKey},
		{Path: "$.rules[2].options.words", Problem: profile.UnknownReference},
		{Path: "$.rules[4]", Problem: strict.Problem(chain.RepeatedRuleID)},
		{Path: "$.reasons.failed", Problem: strict.Problem(chain.BadFailedWords)},
	}
	c, err := build(t, text)
	if got, isErrors := errors.AsType[strict.Errors](err); c != nil || !isErrors || !slices.Equal(got, want) {
		t.Errorf("got %v, %v\nwant %v", c, err, want)
	}
}

func TestLoadGivesEveryFaultAtOnce(t *testing.T) {
	text := `{
	  "v": 2,
	  "extra": true,
	  "sets": {
	    "peers": ["0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"],
	    "lists/words.txt": ["shadows a list file"]
	  },
	  "rules": [
	    {"rule": "keyed", "options": {"key": "nsec1qqqqqqqqqq"}}
	  ]
	}`
	want := strict.Errors{
		{Path: "$.v", Problem: profile.UnknownVersion},
		{Path: "$.extra", Problem: strict.UnknownKey},
		{Path: "$.sets.peers[0]", Problem: config.InlineKey},
		{Path: `$.sets["lists/words.txt"]`, Problem: profile.BadSetName},
		{Path: "$.rules[0].options.key", Problem: config.InlineKey},
	}
	c, err := build(t, text)
	if got, isErrors := errors.AsType[strict.Errors](err); c != nil || !isErrors || !slices.Equal(got, want) {
		t.Errorf("got %v, %v\nwant %v", c, err, want)
	}
}

func TestProfileFaults(t *testing.T) {
	tests := []struct {
		name string
		text string
		want strict.Errors
	}{
		{"no version", `{"rules": [{"rule": "note", "options": {"id": "a"}}]}`,
			strict.Errors{{Path: "$", Problem: strict.MissingVersion}}},
		{"no rules", `{"v": 1}`, strict.Errors{{Path: "$.rules", Problem: profile.NoRules}}},
		{"an empty list of rules", `{"v": 1, "rules": []}`, strict.Errors{{Path: "$.rules", Problem: profile.NoRules}}},
		{"a rule with no name", `{"v": 1, "rules": [{"options": {"id": "a"}}]}`,
			strict.Errors{{Path: "$.rules[0].rule", Problem: profile.UnknownRule}}},
		{"a key in another case", `{"v": 1, "Rules": [{"rule": "note", "options": {"id": "a"}}]}`,
			strict.Errors{{Path: "$.Rules", Problem: strict.KeyInAnotherCase}}},
		{"a key given twice in a rule's options",
			`{"v": 1, "rules": [{"rule": "note", "options": {"id": "a", "id": "b"}}]}`,
			strict.Errors{{Path: "$.rules[0].options.id", Problem: strict.DuplicateKey}}},
		{"options of the wrong type", `{"v": 1, "rules": [{"rule": "note", "options": ["id"]}]}`,
			strict.Errors{{Path: "$.rules[0].options", Problem: strict.WrongType}}},
		{"a reference that isn't one", `{"v": 1, "rules": [{"rule": "note", "options": {"id": "a", "words": "refusal"}}]}`,
			strict.Errors{{Path: "$.rules[0].options.words", Problem: config.BadRef}}},
		{"a list file there isn't",
			`{"v": 1, "rules": [{"rule": "note", "options": {"id": "a", "words": "@lists/other.txt"}}]}`,
			strict.Errors{{Path: "$.rules[0].options.words", Problem: profile.UnknownReference}}},
		{"a secret the instance doesn't name",
			`{"v": 1, "rules": [{"rule": "keyed", "options": {"key": "#secret:salt"}}]}`,
			strict.Errors{{Path: "$.rules[0].options.key", Problem: config.UnknownSecret}}},
		{"a rule its package didn't make", `{"v": 1, "rules": [{"rule": "unmade"}]}`,
			strict.Errors{{Path: "$.rules[0]", Problem: profile.NotMade}}},
		{"a rule whose constructor panics, and every fault after it",
			`{"v": 1, "rules": [{"rule": "panicking"}, {"rule": "notes"}]}`,
			strict.Errors{{Path: "$.rules[0]", Problem: profile.NotMade},
				{Path: "$.rules[1].rule", Problem: profile.UnknownRule}}},
		{"a rule whose ID isn't a rule's name", `{"v": 1, "rules": [{"rule": "capital"}]}`,
			strict.Errors{{Path: "$.rules[0]", Problem: strict.Problem(chain.BadRuleID)}}},
		{"a rule's words on two lines", `{"v": 1, "rules": [{"rule": "worded", "options": {"words": "not\nhere"}}]}`,
			strict.Errors{{Path: "$.rules[0].options.words", Problem: profile.BadWords}}},
		{"a rule's words that end as a rule does",
			`{"v": 1, "rules": [{"rule": "worded", "options": {"words": "not here [kinds]"}}]}`,
			strict.Errors{{Path: "$.rules[0].options.words", Problem: profile.BadWords}}},
		{"a rule's words left empty", `{"v": 1, "rules": [{"rule": "worded", "options": {"words": ""}}]}`,
			strict.Errors{{Path: "$.rules[0].options.words", Problem: profile.BadWords}}},
		{"held words on two lines", `{"v": 1, "reasons": {"held": "held\nfor review"}, "rules": [{"rule": "count"}]}`,
			strict.Errors{{Path: "$.reasons.held", Problem: strict.Problem(chain.BadHeldWords)}}},
		{"failure and held words a client can't read",
			`{"v": 1, "reasons": {"failed": "\t", "held": "held [hold.x]"}, "rules": [{"rule": "count"}]}`,
			strict.Errors{{Path: "$.reasons.failed", Problem: strict.Problem(chain.BadFailedWords)},
				{Path: "$.reasons.held", Problem: strict.Problem(chain.BadHeldWords)}}},
		{"other types answered neither way", `{"v": 1, "otherTypes": "ignore", "rules": [{"rule": "count"}]}`,
			strict.Errors{{Path: "$.otherTypes", Problem: profile.UnknownOtherTypes}}},
		{"other types answered in another case", `{"v": 1, "otherTypes": "Silent", "rules": [{"rule": "count"}]}`,
			strict.Errors{{Path: "$.otherTypes", Problem: profile.UnknownOtherTypes}}},
		{"notes that aren't a list", `{"v": 1, "notes": "one note", "rules": [{"rule": "count"}]}`,
			strict.Errors{{Path: "$.notes", Problem: strict.WrongType}}},
		{"a note that isn't text", `{"v": 1, "notes": ["a note", 2], "rules": [{"rule": "count"}]}`,
			strict.Errors{{Path: "$.notes[1]", Problem: strict.WrongType}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c, err := build(t, test.text)
			if got, isErrors := errors.AsType[strict.Errors](err); c != nil || !isErrors || !slices.Equal(got, test.want) {
				t.Errorf("got %v, %v\nwant %v", c, err, test.want)
			}
		})
	}
}

func TestProfileBuilds(t *testing.T) {
	tests := []struct {
		name string
		text string
	}{
		{"a secret the instance names", `{"v": 1, "rules": [{"rule": "keyed", "options": {"key": "#secret:pepper"}}]}`},
		{"a reference to a list file beside the profile",
			`{"v": 1, "rules": [{"rule": "note", "options": {"id": "a", "words": "@lists/words.txt"}}]}`},
		{"a rule with no options", `{"v": 1, "rules": [{"rule": "count"}]}`},
		{"a rule's words", `{"v": 1, "rules": [{"rule": "worded", "options": {"words": "tag [0] is empty"}}]}`},
		{"notes for whoever reads it", `{"v": 1, "notes": ["the rate is a guess", "kind 1 is for tests"],
		  "rules": [{"rule": "count"}]}`},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if c, err := build(t, test.text); c == nil || err != nil {
				t.Errorf("got %v, %v, want a chain", c, err)
			}
		})
	}
}

// A profile says how its relay's plugin answers a request of a type other than "new": it refuses it unless the
// profile says "silent", the instance's choice, when it leaves it unanswered.
func TestAProfileSaysWhetherItsPluginAnswersOtherTypes(t *testing.T) {
	tests := []struct {
		name    string
		text    string
		answers bool
	}{
		{"left out", `{"v": 1, "rules": [{"rule": "count"}]}`, true},
		{"refused", `{"v": 1, "otherTypes": "reject", "rules": [{"rule": "count"}]}`, true},
		{"unanswered", `{"v": 1, "otherTypes": "silent", "rules": [{"rule": "count"}]}`, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			loaded, err := profile.Load(fstest.MapFS{"p.json": {Data: []byte(test.text)}}, "p.json")
			if err != nil {
				t.Fatalf("Load: %v", err)
			}
			if got := loaded.AnswersOtherTypes(); got != test.answers {
				t.Errorf("AnswersOtherTypes gives %v, want %v", got, test.answers)
			}
		})
	}
}

func TestBuildStopsAtTheBound(t *testing.T) {
	made := 0
	var r profile.Registry
	r.Add("refusing", func(o *profile.Options) policy.Rule {
		made++
		o.Refuse("$", strict.ValueRefused)
		return nil
	})
	entries := strings.Repeat(`{"rule": "refusing"},`, 20)
	text := `{"v": 1, "rules": [` + strings.TrimSuffix(entries, ",") + `]}`
	testkit.CheckSeeds(t, "FuzzBuild", []byte(text))
	loaded, err := profile.Load(fstest.MapFS{"p.json": {Data: []byte(text)}}, "p.json")
	if err != nil {
		t.Fatal(err)
	}
	_, err = profile.Build(loaded, profile.Deps{Rules: &r})
	got, _ := errors.AsType[strict.Errors](err)
	if len(got) != strict.MaximumRefusals+1 || got[len(got)-1].Problem != strict.TooManyRefusals {
		t.Errorf("got %d refusals, %v, want %d and then %q", len(got), err, strict.MaximumRefusals,
			strict.TooManyRefusals)
	}
	if made != strict.MaximumRefusals+1 {
		t.Errorf("made %d rules, want none after the refusal that filled the bound, the %dth", made,
			strict.MaximumRefusals+1)
	}
}
