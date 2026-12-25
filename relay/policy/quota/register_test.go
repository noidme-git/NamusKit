package quota_test

import (
	"errors"
	"slices"
	"testing"
	"testing/fstest"
	"time"

	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/policytest"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/policy/quota"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// built builds a profile, text, as p.json, with the package's rules, which read items with the tests' reader.
func built(text string) (*chain.Chain, error) {
	loaded, err := profile.Load(fstest.MapFS{"p.json": {Data: []byte(text)}}, "p.json")
	if err != nil {
		return nil, err
	}
	var rules profile.Registry
	quota.Register(&rules, reader)
	return profile.Build(loaded, profile.Deps{Rules: &rules})
}

// itemsProfile is a made-up profile for items: every key's first item held for review, one live item a category for
// each key, and a new key's first item a day, each in the profile's words. The hold comes first, as a final refusal
// comes before one that counts: a rejected item sent again is refused as one, not as over a cap it counted toward.
const itemsProfile = `{
  "v": 1,
  "reasons": {"ruleRefs": true, "held": "waiting for a moderator"},
  "rules": [
    {"rule": "hold", "options": {"kinds": [30402], "when": {"newKey": {"first": 1}},
     "words": {"rejected": "turned down by a moderator"}}},
    {"rule": "quota", "options": {"kinds": [30402], "activePerCategory": 1,
     "newKey": {"youngerThan": "7d", "newPerDay": 1}, "words": {"active": "one live item a category"}}}
  ]
}`

func TestRegisterMakesTheRulesAProfileNames(t *testing.T) {
	c, err := built(itemsProfile)
	if err != nil {
		t.Fatalf("Build: %v", err)
	}
	r := &relay{chain: c, facts: &policytest.Facts{}}
	r.facts.Now = func() time.Time { return r.now }
	r.facts.Seen = map[string]time.Time{bob.Signer.PublicKey(): noon.Add(-8 * 24 * time.Hour)}
	r.facts.Tallies = map[string]policy.Tally{"hold:first:" + bob.Signer.PublicKey(): {N: 1}}
	held := alice.Input(item("one", "bikes", noon), noon)
	r.play(t, []step{
		{"an old key's item, its first passed long ago", bob.Input(item("one", "bikes", noon), noon), ""},
		{"its second in the category", bob.Input(item("two", "bikes", noon), noon),
			"blocked: one live item a category [quota.active]"},
		{"a key's first item", held, "restricted: waiting for a moderator [hold.new-key]"},
	})
	r.reject(t, held, noon.Add(time.Hour))
	r.play(t, []step{{"sent again once a moderator rejected it", resent(held, noon.Add(2*time.Hour)),
		"blocked: turned down by a moderator [hold.rejected]"}})
}

func TestRegisterRefusesEachFaultAtItsPath(t *testing.T) {
	tests := []struct {
		name string
		rule string // the profile's one rule
		want strict.Errors
	}{
		{"every fault of a quota at once", `{"rule": "quota", "options": {"newPerDay": -1,
			"words": {"active": "two\nlines"}}}`,
			strict.Errors{
				{Path: "$.rules[0].options.words.active", Problem: profile.BadWords},
				{Path: "$.rules[0].options.kinds", Problem: quota.NoKinds},
				{Path: "$.rules[0].options.newPerDay", Problem: quota.BadMost},
			}},
		{"a quota's kind with no address", `{"rule": "quota", "options": {"kinds": [1], "newPerDay": 1}}`,
			strict.Errors{{Path: "$.rules[0].options.kinds[0]", Problem: quota.BadKind}}},
		{"a new key's cap with no most", `{"rule": "quota", "options": {"kinds": [30402],
			"newKey": {"youngerThan": "7d"}}}`,
			strict.Errors{{Path: "$.rules[0].options.newKey.newPerDay", Problem: quota.NoMost}}},
		{"a quota's misspelt option", `{"rule": "quota", "options": {"kinds": [30402], "newPerDya": 1}}`,
			strict.Errors{{Path: "$.rules[0].options.newPerDya", Problem: strict.UnknownKey}}},
		{"a hold with nothing to hold for", `{"rule": "hold", "options": {"kinds": [30402]}}`,
			strict.Errors{{Path: "$.rules[0].options.when", Problem: quota.NoTriggers}}},
		{"every fault of a hold at once", `{"rule": "hold", "options": {"kinds": [30402],
			"when": {"areas": [{"cell": "tdr1"}]}, "words": {"rejected": "a rule [hold.rejected]"}}}`,
			strict.Errors{
				{Path: "$.rules[0].options.words.rejected", Problem: profile.BadWords},
				{Path: "$.rules[0].options.when.areas[0].until", Problem: quota.NoEnd},
			}},
		{"a hold's option in another case", `{"rule": "hold", "options": {"kinds": [30402],
			"when": {"newkey": {"first": 1}}}}`,
			strict.Errors{{Path: "$.rules[0].options.when.newkey", Problem: strict.KeyInAnotherCase}}},
		{"a hold for logins that weren't attested, which only the gate sees", `{"rule": "hold", "options": {
			"kinds": [30402], "when": {"newKey": {"first": 1}, "noAttest": true}}}`,
			strict.Errors{{Path: "$.rules[0].options.when.noAttest", Problem: quota.AttestationAtGate}}},
		{"noAttest named with nothing", `{"rule": "hold", "options": {"kinds": [30402],
			"when": {"newKey": {"first": 1}, "noAttest": null}}}`,
			strict.Errors{{Path: "$.rules[0].options.when.noAttest", Problem: quota.AttestationAtGate}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			_, err := built(`{"v": 1, "rules": [` + test.rule + `]}`)
			if got, _ := errors.AsType[strict.Errors](err); !slices.Equal(got, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}

	t.Run("a cap by category, with no categories", func(t *testing.T) {
		loaded, err := profile.Load(fstest.MapFS{"p.json": {Data: []byte(`{"v": 1, "rules": [{"rule": "quota",
			"options": {"kinds": [30402], "activePerCategory": 1, "newPerDay": 2}}]}`)}}, "p.json")
		if err != nil {
			t.Fatal(err)
		}
		var rules profile.Registry
		quota.Register(&rules, quota.Reader{Published: publishedOf})
		_, err = profile.Build(loaded, profile.Deps{Rules: &rules})
		want := strict.Errors{{Path: "$.rules[0].options.activePerCategory", Problem: quota.NoCategories}}
		if got, _ := errors.AsType[strict.Errors](err); !slices.Equal(got, want) {
			t.Errorf("got %v, want %v", err, want)
		}
	})

	t.Run("no reader of published dates", func(t *testing.T) {
		defer func() {
			if recover() == nil {
				t.Error("Register took no reader of published dates")
			}
		}()
		quota.Register(&profile.Registry{}, quota.Reader{})
	})
}

// newKeysProfile is a made-up profile that holds a new key's items for review, for a week or until three passed, and
// caps a new key's new items at two a day, and a network's new keys at one a day.
const newKeysProfile = `{
  "v": 1,
  "reasons": {"ruleRefs": true},
  "rules": [
    {"rule": "hold", "options": {"kinds": [30402], "when": {"newKey": {"youngerThan": "7d", "first": 3}}}},
    {"rule": "quota", "options": {"kinds": [30402], "newKey": {"youngerThan": "7d", "newPerDay": 2},
     "newKeysPerNetworkPerDay": 1}}
  ]
}`

func TestAProfileCapsWhatNewKeysSendForReview(t *testing.T) {
	c, err := built(newKeysProfile)
	if err != nil {
		t.Fatalf("Build: %v", err)
	}
	r := &relay{chain: c, facts: &policytest.Facts{}}
	r.facts.Now = func() time.Time { return r.now }
	carol, dave := atHome("carol"), atHome("dave")
	r.play(t, []step{
		{"a new key's first item, held", carol.Input(item("one", "bikes", noon), noon), heldNew},
		{"its second", carol.Input(item("two", "bikes", noon), noon), heldNew},
		{"its third today, over its cap", carol.Input(item("three", "bikes", noon), noon), tightForNew("43200")},
		{"a second new key from the same network", dave.Input(item("one", "bikes", noon), noon),
			"rate-limited: too many new keys from this network today [quota.network retry=43200]"},
		{"the new key's third, the next day", carol.Input(item("three", "bikes", day(1)), day(1)), heldNew},
	})
	if len(r.facts.Holds) != 3 {
		t.Errorf("holding %d items, want the three the caps let through", len(r.facts.Holds))
	}
}
