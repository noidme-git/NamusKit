package budget_test

import (
	"errors"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// readSection reads a profile's budget section as a profile reads it: strictly, refusing a value shaped like a key.
func readSection(section string) (budget.Limits, error) {
	var limits budget.Limits
	err := strict.Decode([]byte(section), &limits, config.RefuseInlineKeys())
	return limits, err
}

// A profile's budget section gives the limits, each by its name in Limits with a lower-case first letter, and each
// rate as a count and the time it refills over, in package config's form: "20s", "1h", "1d" or "30d". Every budget it
// leaves out is off, and a rate with no count is off, whatever its per.
func TestSectionGivesLimits(t *testing.T) {
	tests := []struct {
		name    string
		section string
		want    budget.Limits
	}{
		{"every limit", `{
			"connectionsPerNetwork": 30, "subscriptionsPerConnection": 20, "filtersPerRequest": 50,
			"valuesPerFilter": 64, "geohashCells": true, "maxLimit": 500,
			"readsPerNetwork": {"count": 60, "per": "20s"},
			"wraps": {"kinds": [1059, 21059], "perLogin": {"count": 30, "per": "1h"},
				"perDevice": {"count": 60, "per": "1h"}},
			"reports": {"kinds": [1984], "perLogin": {"count": 10, "per": "1d"}, "perDevice": {"count": 5, "per": "1d"}},
			"newKeysPerNetwork": {"count": 20, "per": "1d"},
			"newKeysPerDevice": {"count": 3, "per": "30d"}
		}`, budget.Limits{
			ConnectionsPerNetwork:      30,
			SubscriptionsPerConnection: 20,
			FiltersPerRequest:          50,
			ValuesPerFilter:            64,
			GeohashCells:               true,
			MaxLimit:                   500,
			ReadsPerNetwork:            budget.Rate{Count: 60, Per: 20 * time.Second},
			Wraps: budget.WriteLimit{Kinds: []nostr.Kind{1059, 21059},
				PerLogin:  budget.Rate{Count: 30, Per: time.Hour},
				PerDevice: budget.Rate{Count: 60, Per: time.Hour}},
			Reports: budget.WriteLimit{Kinds: []nostr.Kind{1984},
				PerLogin:  budget.Rate{Count: 10, Per: 24 * time.Hour},
				PerDevice: budget.Rate{Count: 5, Per: 24 * time.Hour}},
			NewKeysPerNetwork: budget.Rate{Count: 20, Per: 24 * time.Hour},
			NewKeysPerDevice:  budget.Rate{Count: 3, Per: thirtyDays},
		}},
		{"none", `{}`, budget.Limits{}},
		{"a rate with no count", `{"readsPerNetwork": {"per": "1m"}}`,
			budget.Limits{ReadsPerNetwork: budget.Rate{Per: time.Minute}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := readSection(test.section)
			if err != nil {
				t.Fatalf("reading the section: %v", err)
			}
			if !reflect.DeepEqual(got, test.want) {
				t.Errorf("the section gives\n%+v\nwant\n%+v", got, test.want)
			}
		})
	}
}

// A budget section is read as strictly as the rest of a profile, each fault at its path: a name Limits doesn't give,
// such as an abbreviation, or one in another case; a rate's per that isn't a duration in package config's form, or a
// rate that isn't an object; a count that isn't a whole number; and recipients, whose keys a profile never writes.
func TestSectionFaults(t *testing.T) {
	key := strings.Repeat("a", 64)
	tests := []struct {
		name    string
		section string
		want    strict.Errors
	}{
		{"an abbreviation", `{"subsPerSocket": 20}`, strict.Errors{{Path: "$.subsPerSocket", Problem: strict.UnknownKey}}},
		{"a name in another case", `{"MaxLimit": 500}`,
			strict.Errors{{Path: "$.MaxLimit", Problem: strict.KeyInAnotherCase}}},
		{"a per that isn't a duration", `{"readsPerNetwork": {"count": 60, "per": "20"}}`,
			strict.Errors{{Path: "$.readsPerNetwork.per", Problem: config.BadDuration}}},
		{"a per in months", `{"newKeysPerDevice": {"count": 3, "per": "1M"}}`,
			strict.Errors{{Path: "$.newKeysPerDevice.per", Problem: config.BadDuration}}},
		{"a rate's key it doesn't have", `{"readsPerNetwork": {"count": 60, "every": "20s"}}`,
			strict.Errors{{Path: "$.readsPerNetwork.every", Problem: strict.UnknownKey}}},
		{"a rate as a number", `{"readsPerNetwork": 3}`,
			strict.Errors{{Path: "$.readsPerNetwork", Problem: strict.WrongType}}},
		{"a count that isn't whole", `{"wraps": {"kinds": [1059], "perLogin": {"count": 1.5, "per": "1s"}}}`,
			strict.Errors{{Path: "$.wraps.perLogin.count", Problem: strict.BadNumber}}},
		{"recipients", `{"reports": {"kinds": [1984], "recipients": []}}`,
			strict.Errors{{Path: "$.reports.recipients", Problem: strict.UnknownKey}}},
		{"a recipient's key", `{"reports": {"kinds": [1984], "recipients": ["` + key + `"]}}`,
			strict.Errors{{Path: "$.reports.recipients", Problem: strict.UnknownKey},
				{Path: "$.reports.recipients[0]", Problem: config.InlineKey}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			limits, err := readSection(test.section)
			var got strict.Errors
			if !errors.As(err, &got) {
				t.Fatalf("reading the section = %+v, %v; want refusals %v", limits, err, test.want)
			}
			if !reflect.DeepEqual(got, test.want) {
				t.Errorf("reading the section refused\n%v\nwant\n%v", got, test.want)
			}
		})
	}
}
