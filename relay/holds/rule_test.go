package holds_test

import (
	"encoding/json"
	"errors"
	"reflect"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/holds"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// pageRules are two rules as a page gives them: one that holds on the report alone and quarantines, and one that
// waits for distinct reporters.
const pageRules = `[` +
	`{"name":"hold.protected","classes":["class.protected"],"reporters":0,"quarantine":true,"queue":"queue.officer"},` +
	`{"name":"hold.crowd","reasons":["reason.fraud","reason.fake"],"areas":["u4pr"],"reporters":3,"window":"24h",` +
	`"minReporterAge":"7d","reporterLimit":10}]`

func TestRulesReadAPagesRules(t *testing.T) {
	var rules holds.Rules
	if err := json.Unmarshal([]byte(pageRules), &rules); err != nil {
		t.Fatalf("Unmarshal: %v", err)
	}
	want := holds.Rules{
		{Name: "hold.protected", Classes: []string{"class.protected"}, Quarantine: true, Queue: "queue.officer"},
		{Name: "hold.crowd", Reasons: []string{"reason.fraud", "reason.fake"}, Areas: []string{"u4pr"}, Reporters: 3,
			Window: day, MinReporterAge: 7 * day, ReporterLimit: 10},
	}
	if !reflect.DeepEqual(rules, want) {
		t.Errorf("Unmarshal:\n got %+v\nwant %+v", rules, want)
	}
}

func TestRulesRefusals(t *testing.T) {
	tests := []struct {
		name    string
		raw     string
		path    string
		problem strict.Problem
	}{
		{"no name", `[{"classes":["class.a"],"reporters":0}]`, "$[0].name", holds.NoValue},
		{"a name that isn't one", `[{"name":"Hold me","classes":["class.a"],"reporters":0}]`, "$[0].name",
			holds.BadName},
		{"no number of reporters", `[{"name":"hold.a"}]`, "$[0].reporters", holds.NoValue},
		{"a negative number of reporters", `[{"name":"hold.a","reporters":-1}]`, "$[0].reporters", holds.BadCount},
		{"an empty list of reasons", `[{"name":"hold.a","reasons":[],"reporters":1}]`, "$[0].reasons", holds.NoValue},
		{"a reason that isn't one", `[{"name":"hold.a","reasons":[""],"reporters":0}]`, "$[0].reasons[0]",
			cases.BadIdentifier},
		{"a class that isn't one", `[{"name":"hold.a","classes":["` + strings.Repeat("c", 129) + `"],` +
			`"reporters":0}]`, "$[0].classes[0]", cases.BadIdentifier},
		{"an area that isn't a geohash", `[{"name":"hold.a","areas":["u4pa"],"reporters":1}]`, "$[0].areas[0]",
			holds.BadArea},
		{"an area longer than a geohash", `[{"name":"hold.a","areas":["u4pruydqqvjj9"],"reporters":1}]`,
			"$[0].areas[0]", holds.BadArea},
		{"a window of no time", `[{"name":"hold.a","reporters":1,"window":"0h"}]`, "$[0].window", cases.NoTime},
		{"a count of reports with no window", `[{"name":"hold.a","reporters":2}]`, "$[0].window", holds.NoWindow},
		{"a rate with no window", `[{"name":"hold.a","reporters":1,"reporterLimit":5}]`, "$[0].window",
			holds.NoWindow},
		{"a limit of no reports", `[{"name":"hold.a","reporters":1,"window":"1h","reporterLimit":0}]`,
			"$[0].reporterLimit", holds.BadCount},
		{"a reporter's age on a rule that counts no one",
			`[{"name":"hold.a","classes":["class.a"],"reporters":0,"minReporterAge":"7d"}]`, "$[0].minReporterAge",
			holds.NoOneCounted},
		{"a window on a rule that counts no one", `[{"name":"hold.a","classes":["class.a"],"reporters":0,` +
			`"window":"1h"}]`, "$[0].window", holds.NoOneCounted},
		{"a queue that isn't a name", `[{"name":"hold.a","reporters":1,"queue":"staff@example.org"}]`, "$[0].queue",
			holds.BadQueue},
		{"two rules of one name", `[{"name":"hold.a","reporters":1},{"name":"hold.a","reporters":1}]`,
			"$[1].name", holds.TakenName},
		{"a rule of no reporters that names no reason or class", `[{"name":"hold.a","areas":["u4pr"],` +
			`"reporters":0}]`, "$[0].reporters", holds.HoldsEveryReport},
		{"a key a rule doesn't have", `[{"name":"hold.a","reporters":0,"lapse":"1h"}]`, "$[0].lapse",
			strict.UnknownKey},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzRules", []byte(test.raw))
			var rules holds.Rules
			err := json.Unmarshal([]byte(test.raw), &rules)
			var refusals strict.Errors
			if !errors.As(err, &refusals) || len(refusals) != 1 || refusals[0].Path != test.path ||
				refusals[0].Problem != test.problem {
				t.Errorf("Unmarshal(%s) = %v; want %s at %s", test.raw, err, test.problem, test.path)
			}
			if rules != nil {
				t.Errorf("Unmarshal kept %+v; want nothing kept from a page it refuses", rules)
			}
		})
	}
}

func TestRulesAreNoneUntilAPageNamesOne(t *testing.T) {
	var rules holds.Rules
	if err := json.Unmarshal([]byte(`[]`), &rules); err != nil || len(rules) != 0 {
		t.Fatalf("Unmarshal([]) = %+v, %v; want no rules", rules, err)
	}
	report := reportAbout(listing, "reason.short", "class.short", 0, veteran("a"))
	if rule, held := holds.Decide(report, nil, rules); held {
		t.Errorf("Decide = %q, held; want nothing held with no rules", rule.Name)
	}
}
