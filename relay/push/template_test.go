package push_test

import (
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/push"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// sampleSet is a small template set: a call that wakes the app, and a note that says one is waiting.
const sampleSet = `{"v": 1,
 "templates": [
  {"name": "call", "class": "call", "flag": "call", "push": "voip", "collapse": {"rule": "none"},
   "lifetime": "30s", "priority": 10},
  {"name": "note", "class": "note", "flag": "note", "push": "alert", "locKey": "push.note",
   "thread": {"rule": "server", "id": "notes"}, "collapse": {"rule": "asked"}, "lifetime": "1d", "priority": 5,
   "mutableContent": true}
 ],
 "limits": {
  "buckets": [{"name": "pass.all", "scope": "pass", "burst": 5, "refill": 1, "per": "1m"}],
  "classes": [{"class": "call", "buckets": ["pass.all"]}, {"class": "note", "buckets": ["pass.all"]}]
 }
}`

// span is a config.Duration of d.
func span(d time.Duration) config.Duration {
	return config.Duration(d)
}

// refusals reads the refusals an error lists, or fails.
func refusals(t *testing.T, err error) strict.Errors {
	t.Helper()
	var listed strict.Errors
	if !errors.As(err, &listed) {
		t.Fatalf("got %v, want strict.Errors", err)
	}
	return listed
}

func TestATemplateSetReads(t *testing.T) {
	got, err := parseSet(t, []byte(sampleSet))
	if err != nil {
		t.Fatal(err)
	}
	want := push.TemplateSet{V: 1,
		Templates: []push.Template{
			{Name: "call", Class: "call", Flag: "call", Push: push.PushVoIP, Collapse: push.IDRule{Rule: push.RuleNone},
				Lifetime: span(30 * time.Second), Priority: 10},
			{Name: "note", Class: "note", Flag: "note", Push: push.PushAlert, LocKey: "push.note",
				Thread: push.IDRule{Rule: push.RuleServer, ID: "notes"}, Collapse: push.IDRule{Rule: push.RuleAsked},
				Lifetime: span(24 * time.Hour), Priority: 5, MutableContent: true},
		},
		Limits: push.ClassLimits{
			Buckets: []push.Bucket{{Name: "pass.all", Scope: push.ScopePass, Burst: 5, Refill: 1, Per: span(time.Minute)}},
			Classes: []push.ClassLimit{{Class: "call", Buckets: []string{"pass.all"}},
				{Class: "note", Buckets: []string{"pass.all"}}},
		},
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got %+v\nwant %+v", got, want)
	}
}

func TestATemplateCarryingContentIsRefused(t *testing.T) {
	for _, field := range []string{"body", "title", "subtitle"} {
		t.Run(field, func(t *testing.T) {
			input := strings.Replace(sampleSet, `"mutableContent": true`, `"mutableContent": true, "`+field+`": "Hi"`, 1)
			_, err := parseSet(t, []byte(input))
			want := strict.Error{Path: "$.templates[1]." + field, Problem: strict.UnknownKey}
			if got := refusals(t, err); !slices.Contains(got, want) {
				t.Errorf("got %v, want %v among them", got, want)
			}
		})
	}
}

func TestTemplateSetRefusals(t *testing.T) {
	tests := []struct {
		name     string
		old, new string
		want     strict.Errors
	}{
		{"a version this reader doesn't take", `"v": 1`, `"v": 2`,
			strict.Errors{{Path: "$.v", Problem: push.UnsupportedVersion}}},
		{"a name given twice", `"name": "call"`, `"name": "note"`,
			strict.Errors{{Path: "$.templates[1].name", Problem: push.Repeated}}},
		{"a name that isn't plain", `"name": "call"`, `"name": "Call me"`,
			strict.Errors{{Path: "$.templates[0].name", Problem: push.BadName}}},
		{"a push type this package doesn't make", `"push": "voip"`, `"push": "silent"`,
			strict.Errors{{Path: "$.templates[0].push", Problem: push.BadPushType}}},
		{"an alert without a loc-key", `"locKey": "push.note",`, ``,
			strict.Errors{{Path: "$.templates[1].locKey", Problem: push.Missing}}},
		{"a loc-key that isn't plain", `"locKey": "push.note"`, `"locKey": "push note"`,
			strict.Errors{{Path: "$.templates[1].locKey", Problem: push.BadLocKey}}},
		{"an alert without a thread", `"thread": {"rule": "server", "id": "notes"},`, ``,
			strict.Errors{{Path: "$.templates[1].thread", Problem: push.Missing}}},
		{"a wake with a loc-key", `"push": "voip",`, `"push": "voip", "locKey": "push.call",`,
			strict.Errors{{Path: "$.templates[0].locKey", Problem: push.NotTaken}}},
		{"a wake with a thread", `"push": "voip",`, `"push": "voip", "thread": {"rule": "none"},`,
			strict.Errors{{Path: "$.templates[0].thread", Problem: push.NotTaken}}},
		{"a wake with mutable content", `"priority": 10`, `"priority": 10, "mutableContent": true`,
			strict.Errors{{Path: "$.templates[0].mutableContent", Problem: push.NotTaken}}},
		{"a wake with a sound", `"priority": 10`, `"priority": 10, "sound": true`,
			strict.Errors{{Path: "$.templates[0].sound", Problem: push.NotTaken}}},
		{"a wake with an interruption level", `"priority": 10`, `"priority": 10, "interruption": "passive"`,
			strict.Errors{{Path: "$.templates[0].interruption", Problem: push.NotTaken}}},
		{"a wake that also wakes the app's service", `"priority": 10`, `"priority": 10, "contentAvailable": true`,
			strict.Errors{{Path: "$.templates[0].contentAvailable", Problem: push.NotTaken}}},
		{"an interruption level that needs Apple's leave", `"mutableContent": true`,
			`"mutableContent": true, "interruption": "critical"`,
			strict.Errors{{Path: "$.templates[1].interruption", Problem: push.BadInterruption}}},
		{"a passive alert with a sound", `"mutableContent": true`,
			`"mutableContent": true, "interruption": "passive", "sound": true`,
			strict.Errors{{Path: "$.templates[1].sound", Problem: push.NotTaken}}},
		{"a value under the push's own key", `"mutableContent": true`,
			`"mutableContent": true, "values": [{"key": "aps", "kind": "id"}]`,
			strict.Errors{{Path: "$.templates[1].values[0].key", Problem: push.ReservedKey}}},
		{"a value that could carry content", `"mutableContent": true`,
			`"mutableContent": true, "values": [{"key": "text", "kind": "text"}]`,
			strict.Errors{{Path: "$.templates[1].values[0].kind", Problem: push.BadValueKind}}},
		{"a value with no kind", `"mutableContent": true`, `"mutableContent": true, "values": [{"key": "count"}]`,
			strict.Errors{{Path: "$.templates[1].values[0].kind", Problem: push.Missing}}},
		{"a value given twice", `"mutableContent": true`,
			`"mutableContent": true, "values": [{"key": "count", "kind": "count"}, {"key": "count", "kind": "id"}]`,
			strict.Errors{{Path: "$.templates[1].values[1].key", Problem: push.Repeated}}},
		{"no collapse rule", `"collapse": {"rule": "none"},`, ``,
			strict.Errors{{Path: "$.templates[0].collapse", Problem: push.Missing}}},
		{"a rule this package doesn't take", `{"rule": "none"}`, `{"rule": "never"}`,
			strict.Errors{{Path: "$.templates[0].collapse.rule", Problem: push.BadRule}}},
		{"a server rule without its ID", `{"rule": "server", "id": "notes"}`, `{"rule": "server"}`,
			strict.Errors{{Path: "$.templates[1].thread.id", Problem: push.Missing}}},
		{"a server rule with a prefix", `"id": "notes"`, `"id": "notes", "prefix": "n-"`,
			strict.Errors{{Path: "$.templates[1].thread.prefix", Problem: push.NotTaken}}},
		{"an asked rule with an ID", `{"rule": "asked"}`, `{"rule": "asked", "id": "notes"}`,
			strict.Errors{{Path: "$.templates[1].collapse.id", Problem: push.NotTaken}}},
		{"no rule with an ID", `{"rule": "none"}`, `{"rule": "none", "id": "calls"}`,
			strict.Errors{{Path: "$.templates[0].collapse.id", Problem: push.NotTaken}}},
		{"an ID longer than APNs takes", `"id": "notes"`, `"id": "` + strings.Repeat("n", 65) + `"`,
			strict.Errors{{Path: "$.templates[1].thread.id", Problem: push.BadID}}},
		{"a prefix that leaves no room", `{"rule": "asked"}`, `{"rule": "asked", "prefix": "` +
			strings.Repeat("n", 64) + `"}`, strict.Errors{{Path: "$.templates[1].collapse.prefix", Problem: push.BadID}}},
		{"no lifetime", `"lifetime": "30s",`, ``,
			strict.Errors{{Path: "$.templates[0].lifetime", Problem: push.BadSpan}}},
		{"a priority APNs doesn't take", `"priority": 5`, `"priority": 7`,
			strict.Errors{{Path: "$.templates[1].priority", Problem: push.BadPriority}}},
		{"no class", `"class": "call", `, ``,
			strict.Errors{{Path: "$.templates[0].class", Problem: push.Missing},
				{Path: "$.limits.classes[0].class", Problem: push.UnknownClass}}},
		{"no flag", `"flag": "call", `, ``,
			strict.Errors{{Path: "$.templates[0].flag", Problem: push.Missing}}},
		{"a class with no limits", `"class": "note"`, `"class": "memo"`,
			strict.Errors{{Path: "$.templates[1].class", Problem: push.UnlimitedClass},
				{Path: "$.limits.classes[1].class", Problem: push.UnknownClass}}},
		{"an unknown scope", `"scope": "pass"`, `"scope": "user"`,
			strict.Errors{{Path: "$.limits.buckets[0].scope", Problem: push.BadScope}}},
		{"no burst", `"burst": 5`, `"burst": 0`,
			strict.Errors{{Path: "$.limits.buckets[0].burst", Problem: push.BadCount}}},
		{"no refill", `"refill": 1`, `"refill": 0`,
			strict.Errors{{Path: "$.limits.buckets[0].refill", Problem: push.BadCount}}},
		{"a refill over no time", `"per": "1m"`, `"per": "0s"`,
			strict.Errors{{Path: "$.limits.buckets[0].per", Problem: push.BadSpan}}},
		{"a bucket no class takes from", `"per": "1m"}`, `"per": "1m"},
			{"name": "pass.spare", "scope": "pass", "burst": 1, "refill": 1, "per": "1h"}`,
			strict.Errors{{Path: "$.limits.buckets[1]", Problem: push.UnusedBucket}}},
		{"a bucket named twice", `"per": "1m"}`, `"per": "1m"},
			{"name": "pass.all", "scope": "device", "burst": 1, "refill": 1, "per": "1h"}`,
			strict.Errors{{Path: "$.limits.buckets[1].name", Problem: push.Repeated}}},
		{"a class naming a bucket the limits don't give", `{"class": "note", "buckets": ["pass.all"]}`,
			`{"class": "note", "buckets": ["pass.none"]}`,
			strict.Errors{{Path: "$.limits.classes[1].buckets[0]", Problem: push.UnknownBucket}}},
		{"a class naming one bucket twice", `{"class": "note", "buckets": ["pass.all"]}`,
			`{"class": "note", "buckets": ["pass.all", "pass.all"]}`,
			strict.Errors{{Path: "$.limits.classes[1].buckets[1]", Problem: push.Repeated}}},
		{"a class taking from no bucket", `{"class": "note", "buckets": ["pass.all"]}`, `{"class": "note"}`,
			strict.Errors{{Path: "$.limits.classes[1].buckets", Problem: push.Missing}}},
		{"a class given twice", `{"class": "note", "buckets": ["pass.all"]}`,
			`{"class": "note", "buckets": ["pass.all"]}, {"class": "note", "buckets": ["pass.all"]}`,
			strict.Errors{{Path: "$.limits.classes[2].class", Problem: push.Repeated}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			input := strings.Replace(sampleSet, test.old, test.new, 1)
			if input == sampleSet {
				t.Fatal("the change matched nothing")
			}
			_, err := parseSet(t, []byte(input))
			if got := refusals(t, err); !slices.Equal(got, test.want) {
				t.Errorf("got %v\nwant %v", got, test.want)
			}
		})
	}
}

func TestATemplateSetWithNoTemplatesIsRefused(t *testing.T) {
	_, err := parseSet(t, []byte(`{"v": 1, "templates": [], "limits": {"buckets": [], "classes": []}}`))
	want := strict.Errors{{Path: "$.templates", Problem: push.Missing}}
	if got := refusals(t, err); !slices.Equal(got, want) {
		t.Errorf("got %v, want %v", got, want)
	}
}

func TestATemplateSetIsReadAsAFile(t *testing.T) {
	_, err := parseSet(t, []byte(strings.Replace(sampleSet, `"v": 1,`, ``, 1)))
	want := strict.Error{Path: "$", Problem: strict.MissingVersion}
	if got := refusals(t, err); !slices.Contains(got, want) {
		t.Errorf("got %v, want %v among them", got, want)
	}
}

// A file's refusals keep strict's bounds, as every relay file's do: at most strict.MaximumRefusals of them, then
// strict.TooManyRefusals in the place of the next.
func TestPushRefusalsKeepStrictsBounds(t *testing.T) {
	twenty := func(item string) string { return strings.TrimSuffix(strings.Repeat(item+",", 20), ",") }
	for name, parse := range map[string]func() error{
		"a template set": func() error {
			_, err := parseSet(t, []byte(`{"v": 1, "templates": [`+twenty(`{"name": "Call"}`)+
				`], "limits": {"buckets": [], "classes": []}}`))
			return err
		},
		"a profile": func() error {
			_, err := parseProfile(t, []byte(strings.Replace(sampleProfile,
				`[{"name": "call", "bit": 1}, {"name": "note", "bit": 2}]`, "["+twenty(`{"name": "Flag", "bit": 1}`)+"]",
				1)), profileScope())
			return err
		},
	} {
		t.Run(name, func(t *testing.T) {
			got := refusals(t, parse())
			if len(got) != strict.MaximumRefusals+1 || got[len(got)-1].Problem != strict.TooManyRefusals {
				t.Errorf("got %d refusals, want %d, the last %q: %v", len(got), strict.MaximumRefusals+1,
					strict.TooManyRefusals, got)
			}
		})
	}
}

// TestAnIDRuleTakesWhatARequestMayAsk: only an asked rule takes an ID a request asks for, one of 1 to 64 ASCII
// letters, digits, ".", "_" and "-" that starts with the rule's prefix; a rule with its own ID, or none, takes none.
func TestAnIDRuleTakesWhatARequestMayAsk(t *testing.T) {
	longest := strings.Repeat("a", 64)
	tests := []struct {
		name  string
		rule  push.IDRule
		id    string
		takes bool
	}{
		{"an asked rule, an ID", push.IDRule{Rule: push.RuleAsked}, "watch_1.a-B", true},
		{"an asked rule, an ID of 64 bytes", push.IDRule{Rule: push.RuleAsked}, longest, true},
		{"an asked rule, an ID of 65 bytes", push.IDRule{Rule: push.RuleAsked}, longest + "a", false},
		{"an asked rule, no ID", push.IDRule{Rule: push.RuleAsked}, "", false},
		{"an asked rule, an ID with a space", push.IDRule{Rule: push.RuleAsked}, "watch 1", false},
		{"an asked rule, an ID that isn't ASCII", push.IDRule{Rule: push.RuleAsked}, "wätch", false},
		{"a prefix, an ID that starts with it", push.IDRule{Rule: push.RuleAsked, Prefix: "area-"}, "area-1", true},
		{"a prefix, an ID that doesn't", push.IDRule{Rule: push.RuleAsked, Prefix: "area-"}, "chat-1", false},
		{"a prefix, the prefix alone", push.IDRule{Rule: push.RuleAsked, Prefix: "area-"}, "area-", true},
		{"a server rule", push.IDRule{Rule: push.RuleServer, ID: "alerts"}, "alerts", false},
		{"no rule", push.IDRule{Rule: push.RuleNone}, "alerts", false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := test.rule.Takes(test.id); got != test.takes {
				t.Errorf("%+v takes %q: %t, want %t", test.rule, test.id, got, test.takes)
			}
		})
	}
}
