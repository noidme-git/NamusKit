package cases_test

import (
	"errors"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// sampleTable is a page's clock table with made-up classes and values, as a test's: an operator's real classes and
// values are set with counsel, in its own page.
const sampleTable = `{
	"urgent": {"resolveWithin": "2h", "warnBefore": "1h", "pageBefore": "30m"},
	"complaint": {"acknowledgeWithin": "24h", "resolveWithin": "7d", "warnBefore": "6h"},
	"request": {"acknowledgeWithin": "1d", "resolveWithin": "30d", "pageBefore": "2h"},
	"answer-only": {"acknowledgeWithin": "90m"}
}`

// readTable reads a table as a page's reader does, strictly.
func readTable(t *testing.T, raw string) cases.Table {
	t.Helper()
	var table cases.Table
	if err := strict.Decode([]byte(raw), &table); err != nil {
		t.Fatalf("strict.Decode(table): %v", err)
	}
	return table
}

// newCase is a case of class, not yet opened.
func newCase(class string) cases.Case {
	return cases.Case{ID: "report-1", Kind: cases.Report, Subject: cases.Subject{Type: cases.SubjectKey,
		Value: sampleKey}, Reason: "spam", Class: class}
}

func TestATableIsReadAsItsClocks(t *testing.T) {
	want := cases.Table{
		"urgent":      {ResolveWithin: 2 * time.Hour, WarnBefore: time.Hour, PageBefore: 30 * time.Minute},
		"complaint":   {AcknowledgeWithin: 24 * time.Hour, ResolveWithin: 7 * 24 * time.Hour, WarnBefore: 6 * time.Hour},
		"request":     {AcknowledgeWithin: 24 * time.Hour, ResolveWithin: 30 * 24 * time.Hour, PageBefore: 2 * time.Hour},
		"answer-only": {AcknowledgeWithin: 90 * time.Minute},
	}
	if got := readTable(t, sampleTable); !reflect.DeepEqual(got, want) {
		t.Errorf("the sample table:\n got %v\nwant %v", got, want)
	}
}

func TestEachClassHasItsDueTimes(t *testing.T) {
	table := readTable(t, sampleTable)
	opened := at(1_800_000_000)
	tests := []struct {
		class string
		want  cases.Due
	}{
		{"urgent", cases.Due{Resolve: at(1_800_007_200)}},
		{"complaint", cases.Due{Acknowledge: at(1_800_086_400), Resolve: at(1_800_604_800)}},
		{"request", cases.Due{Acknowledge: at(1_800_086_400), Resolve: at(1_802_592_000)}},
		{"answer-only", cases.Due{Acknowledge: at(1_800_005_400)}},
		{"a class the table doesn't name", cases.Due{}},
		{"", cases.Due{}},
	}
	for _, test := range tests {
		t.Run(test.class, func(t *testing.T) {
			if got := table[test.class].Due(opened); got != test.want {
				t.Errorf("Due(opened) = %v, want %v", got, test.want)
			}
			c, err := cases.Open(newCase(test.class), opened, table)
			if err != nil {
				t.Fatalf("Open: %v", err)
			}
			if c.Due != test.want {
				t.Errorf("Open gave due times %v, want %v", c.Due, test.want)
			}
		})
	}
}

func TestAnEmptyTableGivesNoClock(t *testing.T) {
	for name, table := range map[string]cases.Table{"none": nil, "read from {}": readTable(t, `{}`)} {
		t.Run(name, func(t *testing.T) {
			c, err := cases.Open(newCase("urgent"), at(1_800_000_000), table)
			if err != nil {
				t.Fatalf("Open: %v", err)
			}
			if c.Due != (cases.Due{}) {
				t.Errorf("Open gave due times %v with an empty table, want none", c.Due)
			}
		})
	}
}

func TestOpenStartsTheTrail(t *testing.T) {
	opened := time.Unix(1_800_000_000, 750).In(time.FixedZone("", 19800))
	c, err := cases.Open(newCase("urgent"), opened, readTable(t, sampleTable))
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	want := newCase("urgent")
	want.Due = cases.Due{Resolve: at(1_800_007_200)}
	want.Trail = []cases.Step{{State: cases.Received, At: at(1_800_000_000)}}
	if !reflect.DeepEqual(c, want) {
		t.Errorf("Open:\n got %#v\nwant %#v", c, want)
	}
}

func TestOpenRefusesACaseItCantOpen(t *testing.T) {
	opened := newCase("urgent")
	opened.Trail = []cases.Step{{State: cases.Received, At: at(1_800_000_000)}}
	promised := newCase("urgent")
	promised.Due = cases.Due{Resolve: at(1_800_007_200)}
	noReason := newCase("urgent")
	noReason.Reason = ""
	tests := []struct {
		name string
		c    cases.Case
		want strict.Errors
	}{
		{"one already opened", opened, strict.Errors{{Path: "$.trail", Problem: cases.AlreadyOpened}}},
		{"one with due times", promised, strict.Errors{{Path: "$.due", Problem: cases.AlreadyOpened}}},
		{"a report with no reason", noReason, strict.Errors{{Path: "$.reason", Problem: cases.NoValue}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			c, err := cases.Open(test.c, at(1_800_000_000), nil)
			var refusals strict.Errors
			if !errors.As(err, &refusals) || !reflect.DeepEqual(refusals, test.want) {
				t.Errorf("Open: %v, want %v", err, test.want)
			}
			if !reflect.DeepEqual(c, cases.Case{}) {
				t.Errorf("Open gave %#v with its refusals, want no case", c)
			}
		})
	}
}

func TestATableIsReadStrictly(t *testing.T) {
	refused := func(path string, problem strict.Problem) strict.Errors {
		return strict.Errors{{Path: path, Problem: problem}}
	}
	tests := []struct {
		name string
		raw  string
		want strict.Errors
	}{
		{"an unknown key", `{"c": {"resolveWithin": "2h", "warn": "1h"}}`, refused("$.c.warn", strict.UnknownKey)},
		{"a key in another case", `{"c": {"ResolveWithin": "2h"}}`, refused("$.c.ResolveWithin",
			strict.KeyInAnotherCase)},
		{"a duration that isn't one", `{"c": {"resolveWithin": "2 hours"}}`, refused("$.c.resolveWithin",
			config.BadDuration)},
		{"a duration as a number", `{"c": {"resolveWithin": 7200}}`, refused("$.c.resolveWithin", strict.WrongType)},
		{"a clock that promises nothing", `{"c": {"warnBefore": "1h"}}`, refused("$.c", cases.NoPromise)},
		{"an empty clock", `{"c": {}}`, refused("$.c", cases.NoPromise)},
		{"a promise of no time", `{"c": {"acknowledgeWithin": "0s", "resolveWithin": "2h"}}`,
			refused("$.c.acknowledgeWithin", cases.NoTime)},
		{"a point of no time", `{"c": {"resolveWithin": "2h", "pageBefore": "0m"}}`,
			refused("$.c.pageBefore", cases.NoTime)},
		{"a warning as long as the promise", `{"c": {"resolveWithin": "2h", "warnBefore": "120m"}}`,
			refused("$.c.warnBefore", cases.PointTooEarly)},
		{"a page longer than the shorter promise", `{"c": {"acknowledgeWithin": "1h", "resolveWithin": "2d", ` +
			`"pageBefore": "90m"}}`, refused("$.c.pageBefore", cases.PointTooEarly)},
		{"a page as early as the warning", `{"c": {"resolveWithin": "2h", "warnBefore": "30m", "pageBefore": "30m"}}`,
			refused("$.c.pageBefore", cases.PageBeforeWarning)},
		{"a page before the warning", `{"c": {"resolveWithin": "2h", "warnBefore": "30m", "pageBefore": "1h"}}`,
			refused("$.c.pageBefore", cases.PageBeforeWarning)},
		{"a class with no name", `{"": {"resolveWithin": "2h"}}`, refused("$", cases.BadIdentifier)},
		{"a class over 128 bytes", `{"` + strings.Repeat("c", 129) + `": {"resolveWithin": "2h"}}`,
			refused("$", cases.BadIdentifier)},
		{"a class given twice", `{"c": {"resolveWithin": "2h"}, "c": {"resolveWithin": "3h"}}`,
			refused(`$.c`, strict.DuplicateKey)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzTable", []byte(test.raw))
			var table cases.Table
			err := strict.Decode([]byte(test.raw), &table)
			var refusals strict.Errors
			if !errors.As(err, &refusals) || !reflect.DeepEqual(refusals, test.want) {
				t.Errorf("strict.Decode: %v, want %v", err, test.want)
			}
			if table != nil {
				t.Errorf("strict.Decode stored %v with its refusals, want nothing", table)
			}
		})
	}
	var page struct {
		Clocks cases.Table `json:"clocks"`
	}
	err := strict.Decode([]byte(`{"clocks": {"c": {"warnBefore": "1h"}}}`), &page)
	if want := (strict.Errors{{Path: "$.clocks.c", Problem: cases.NoPromise}}); !reflect.DeepEqual(err, want) {
		t.Errorf("a table in a page: %v, want %v", err, want)
	}
}
