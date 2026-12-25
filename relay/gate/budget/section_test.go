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
			"connectionsPerNetwork": 30, "connectionsPerSite": 120, "subscriptionsPerConnection": 20,
			"filtersPerRequest": 50, "valuesPerFilter": 64, "geohashCells": true, "maxLimit": 500,
			"readsPerNetwork": {"count": 60, "per": "20s"}, "readsPerSite": {"count": 240, "per": "20s"},
			"wraps": {"kinds": [1059, 21059], "perLogin": {"count": 30, "per": "1h"},
				"perDevice": {"count": 60, "per": "1h"}},
			"reports": {"kinds": [1984], "perLogin": {"count": 10, "per": "1d"}, "perDevice": {"count": 5, "per": "1d"}},
			"newKeysPerNetwork": {"count": 20, "per": "1d"}, "newKeysPerSite": {"count": 80, "per": "1d"},
			"newKeysPerDevice": {"count": 3, "per": "30d"}
		}`, budget.Limits{
			ConnectionsPerNetwork:      30,
			ConnectionsPerSite:         120,
			SubscriptionsPerConnection: 20,
			FiltersPerRequest:          50,
			ValuesPerFilter:            64,
			GeohashCells:               true,
			MaxLimit:                   500,
			ReadsPerNetwork:            budget.Rate{Count: 60, Per: 20 * time.Second},
			ReadsPerSite:               budget.Rate{Count: 240, Per: 20 * time.Second},
			Wraps: budget.WriteLimit{Kinds: []nostr.Kind{1059, 21059},
				PerLogin:  budget.Rate{Count: 30, Per: time.Hour},
				PerDevice: budget.Rate{Count: 60, Per: time.Hour}},
			Reports: budget.WriteLimit{Kinds: []nostr.Kind{1984},
				PerLogin:  budget.Rate{Count: 10, Per: 24 * time.Hour},
				PerDevice: budget.Rate{Count: 5, Per: 24 * time.Hour}},
			NewKeysPerNetwork: budget.Rate{Count: 20, Per: 24 * time.Hour},
			NewKeysPerSite:    budget.Rate{Count: 80, Per: 24 * time.Hour},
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

// checkSection reads a profile's budget section and checks its values, as a profile does, at the section's path, $.
func checkSection(section string) error {
	limits, err := readSection(section)
	if err != nil {
		return err
	}
	var refusals strict.Collector
	limits.Check(&refusals, "$")
	return refusals.Err()
}

// Check refuses each limit a budget can't keep, at its path, all at once: a number or a rate's count below zero; a
// count with no time to refill it over, at its per; a class's kind NIP-01 doesn't have, outside 0 to 65,535, at its
// place, paced or not, since no event has it; and a rate for a class of writes that names no kinds, since a profile
// gives no recipients, so that it paces nothing, at the class's kinds. A rate with no count is off, whatever its per,
// and a class with kinds and no rate paces nothing and is left alone.
func TestSectionChecks(t *testing.T) {
	tests := []struct {
		name    string
		section string
		want    strict.Errors // nil for a section Check takes
	}{
		{"a number below zero", `{"valuesPerFilter": -1}`,
			strict.Errors{{Path: "$.valuesPerFilter", Problem: budget.BelowZero}}},
		{"every number below zero", `{"connectionsPerNetwork": -1, "connectionsPerSite": -1,
			"subscriptionsPerConnection": -1, "filtersPerRequest": -1, "valuesPerFilter": -1, "maxLimit": -1}`,
			strict.Errors{
				{Path: "$.connectionsPerNetwork", Problem: budget.BelowZero},
				{Path: "$.connectionsPerSite", Problem: budget.BelowZero},
				{Path: "$.subscriptionsPerConnection", Problem: budget.BelowZero},
				{Path: "$.filtersPerRequest", Problem: budget.BelowZero},
				{Path: "$.valuesPerFilter", Problem: budget.BelowZero},
				{Path: "$.maxLimit", Problem: budget.BelowZero},
			}},
		{"a rate's count below zero", `{"readsPerNetwork": {"count": -1, "per": "1s"}}`,
			strict.Errors{{Path: "$.readsPerNetwork.count", Problem: budget.BelowZero}}},
		{"a count with no per", `{"newKeysPerDevice": {"count": 3}}`,
			strict.Errors{{Path: "$.newKeysPerDevice.per", Problem: budget.NoTimeToRefill}}},
		{"a count over no time", `{"newKeysPerNetwork": {"count": 20, "per": "0s"}}`,
			strict.Errors{{Path: "$.newKeysPerNetwork.per", Problem: budget.NoTimeToRefill}}},
		{"wraps paced with no kinds", `{"wraps": {"perLogin": {"count": 30, "per": "1h"}}}`,
			strict.Errors{{Path: "$.wraps.kinds", Problem: budget.PacesNothing}}},
		{"reports paced per device with an empty list of kinds",
			`{"reports": {"kinds": [], "perDevice": {"count": 5, "per": "1d"}}}`,
			strict.Errors{{Path: "$.reports.kinds", Problem: budget.PacesNothing}}},
		{"a class's rate over no time", `{"reports": {"kinds": [1984], "perLogin": {"count": 5}}}`,
			strict.Errors{{Path: "$.reports.perLogin.per", Problem: budget.NoTimeToRefill}}},
		{"wraps paced by a kind NIP-01 doesn't have",
			`{"wraps": {"kinds": [105900], "perLogin": {"count": 30, "per": "1h"}}}`,
			strict.Errors{{Path: "$.wraps.kinds[0]", Problem: nostr.OutOfRange}}},
		{"kinds on each side of NIP-01's", `{"wraps": {"kinds": [0, 65535, 65536, -1, 1059],
			"perDevice": {"count": 60, "per": "1h"}}}`, strict.Errors{
			{Path: "$.wraps.kinds[2]", Problem: nostr.OutOfRange},
			{Path: "$.wraps.kinds[3]", Problem: nostr.OutOfRange},
		}},
		{"a kind NIP-01 doesn't have, in a class with no rate", `{"reports": {"kinds": [-1984]}}`,
			strict.Errors{{Path: "$.reports.kinds[0]", Problem: nostr.OutOfRange}}},
		{"faults in every part, in the section's order", `{"maxLimit": -5, "readsPerNetwork": {"count": 4},
			"wraps": {"perDevice": {"count": -2, "per": "1h"}}, "newKeysPerDevice": {"count": 3}}`, strict.Errors{
			{Path: "$.maxLimit", Problem: budget.BelowZero},
			{Path: "$.readsPerNetwork.per", Problem: budget.NoTimeToRefill},
			{Path: "$.wraps.perDevice.count", Problem: budget.BelowZero},
			{Path: "$.newKeysPerDevice.per", Problem: budget.NoTimeToRefill},
		}},
		{"a site's rates, over no time and below zero",
			`{"readsPerSite": {"count": 240}, "newKeysPerSite": {"count": -1, "per": "1d"}}`, strict.Errors{
				{Path: "$.readsPerSite.per", Problem: budget.NoTimeToRefill},
				{Path: "$.newKeysPerSite.count", Problem: budget.BelowZero},
			}},
		{"a rate with no count, over no time", `{"readsPerNetwork": {"per": "0s"}}`, nil},
		{"a class with kinds and no rate", `{"wraps": {"kinds": [1059]}}`, nil},
		{"every limit at zero", `{"connectionsPerNetwork": 0, "maxLimit": 0, "wraps": {"perLogin": {"count": 0}}}`, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			err := checkSection(test.section)
			var got strict.Errors
			if err != nil && !errors.As(err, &got) {
				t.Fatalf("checking the section: %v; want strict's refusals", err)
			}
			if !reflect.DeepEqual(got, test.want) {
				t.Errorf("checking the section refused\n%v\nwant\n%v", got, test.want)
			}
		})
	}
}
