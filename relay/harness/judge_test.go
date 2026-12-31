package harness

import (
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// Judging a run. A fact's tagged test runs strfry, observes the fact's answer, and holds it to the facts file's record
// of the fact (judge). It fails, giving what it observed as the file writes the answer, while the fact is unknown, so
// the answer can be recorded, and while the run disagrees with the record, so each run checks every recorded answer,
// read from strfry's source or observed by a run before.

// judge holds what a run of a fact's tagged test observed to the facts file's record of the fact with the ID given:
// for a store fact, strfry's outcome of each of its cases, by the case's name; for any other, its answer, of the type
// the fact reads. It gives nil when the run agrees with the record, and otherwise an error that gives what the run
// observed, as the facts file writes the answer: when the fact is unknown, or the run disagrees, or observed isn't
// an answer the file can hold.
func (r recordedFacts) judge(id string, observed any) error {
	facts := pinnedFacts()
	index := slices.IndexFunc(facts, func(f fact) bool { return f.id == id })
	if index < 0 {
		return fmt.Errorf("%s isn't a fact the harness pins", id)
	}
	f := facts[index]
	if err := f.holds(observed); err != nil {
		return fmt.Errorf("%s: %w", id, err)
	}
	record, known := r.records[id]
	if !known {
		return fmt.Errorf("%s is unknown in %s; this run observed %s", id, factsPath, written(observed))
	}
	if differences := r.differences(f, observed); len(differences) > 0 {
		return fmt.Errorf("%s, recorded from %s (%s), disagrees with this run: %s", id, record.from, record.note,
			strings.Join(differences, "; "))
	}
	return nil
}

// holds checks that observed is an answer the facts file can hold for the fact: for a store fact, strfry's outcome
// of each of its cases and no other; for any other, an answer of the type it reads that its check takes.
func (f fact) holds(observed any) error {
	if f.cases == nil {
		answer, isAnswer := observed.(valueAnswer)
		if !isAnswer || reflect.TypeOf(answer) != reflect.TypeOf(f.newAnswer()) {
			return fmt.Errorf("an observation of %T, not of the fact's answer", observed)
		}
		var refusals strict.Collector
		answer.check(&refusals, "$")
		if err := refusals.Err(); err != nil {
			return fmt.Errorf("an answer the facts file can't hold: %w", err)
		}
		return nil
	}
	outcomes, isOutcomes := observed.(map[string]storeOutcome)
	if !isOutcomes {
		return fmt.Errorf("an observation of %T, not of strfry's outcome of each case", observed)
	}
	var problems []error
	for _, name := range slices.Sorted(maps.Keys(outcomes)) {
		if !slices.Contains(f.cases, name) {
			problems = append(problems, fmt.Errorf("%s: %s", name, unknownCase))
		}
	}
	for _, name := range f.cases {
		if _, seen := outcomes[name]; !seen {
			problems = append(problems, fmt.Errorf("%s: not observed", name))
		}
	}
	return errors.Join(problems...)
}

// differences gives each way observed, an answer the fact holds, differs from the fact's recorded answer: for a store
// fact, each case strfry's outcome differs in, then the outcome of every case, as the run observed it; for any
// other, the recorded answer and the one observed, unless the recorded one admits the run's.
func (r recordedFacts) differences(f fact, observed any) []string {
	if f.cases == nil {
		recorded, answer := r.values[f.id], observed.(valueAnswer)
		if bound, isBound := recorded.(boundAnswer); isBound && bound.admits(answer) ||
			!isBound && reflect.DeepEqual(recorded, answer) {
			return nil
		}
		return []string{fmt.Sprintf("it records %s; this run observed %s", written(recorded), written(answer))}
	}
	var differences []string
	outcomes := observed.(map[string]storeOutcome)
	for _, name := range f.cases {
		recorded, outcome := r.stores[name], outcomes[name]
		if !slices.Equal(recorded.answers, outcome.answers) || !slices.Equal(recorded.stored, outcome.stored) {
			differences = append(differences, fmt.Sprintf("%s: it records %s; this run observed %s", name,
				written(recorded), written(outcome)))
		}
	}
	if differences == nil {
		return nil
	}
	return append(differences, "of every case, this run observed "+written(outcomes))
}

// boundAnswer is a value answer that records a bound, which a run agrees with by staying within it, as a run that
// sees strfry delete an expired event sooner than the most it was recorded taking agrees with the record.
type boundAnswer interface {
	valueAnswer
	// admits reports whether observed, a run's answer of the same type, agrees with the recorded answer.
	admits(observed valueAnswer) bool
}

// admits reports whether a run that observed strfry delete an expired event agrees with the recorded answer: it
// deletes, or doesn't, alike, keeps the event written last alike, and deletes within as many seconds as the most
// recorded, or fewer.
func (a *expiredDeletion) admits(observed valueAnswer) bool {
	run := observed.(*expiredDeletion)
	return *run.Deletes == *a.Deletes && *run.KeepsTheLastWritten == *a.KeepsTheLastWritten &&
		*run.WithinSeconds <= *a.WithinSeconds
}

// written is value as JSON, as the facts file writes it.
func written(value any) string {
	data, err := json.Marshal(value)
	if err != nil {
		return fmt.Sprintf("(not written: %v)", err)
	}
	return string(data)
}

// pointer gives a pointer to value, as an answer's keys hold their values.
func pointer[T any](value T) *T {
	return &value
}

func TestJudgeHoldsARunToTheFactsRecord(t *testing.T) {
	cases := storeCases(t)
	outcomesOf := func(id string) map[string]storeOutcome {
		outcomes := map[string]storeOutcome{}
		for _, name := range casesOf(id) {
			outcome, err := cases[name].outcome()
			if err != nil {
				t.Fatal(err)
			}
			outcomes[name] = outcome
		}
		return outcomes
	}
	asTheVectorsHaveIt := outcomesOf("older-version")
	const refused = "replaceable-refuses-an-older-version-after-a-newer-one"
	keptTheOlder := maps.Clone(asTheVectorsHaveIt)
	keptTheOlder[refused] = storeOutcome{answers: asTheVectorsHaveIt[refused].answers, stored: []int{1}}
	oneUnseen := maps.Clone(asTheVectorsHaveIt)
	delete(oneUnseen, refused)
	servedNothing := maps.Clone(asTheVectorsHaveIt)
	servedNothing[refused] = storeOutcome{answers: asTheVectorsHaveIt[refused].answers}
	oneMore := maps.Clone(asTheVectorsHaveIt)
	oneMore["ephemeral-is-never-kept"] = asTheVectorsHaveIt[refused]
	deletion := func(within int64, keepsTheLast bool) *expiredDeletion {
		return &expiredDeletion{Deletes: pointer(true), WithinSeconds: pointer(within),
			KeepsTheLastWritten: pointer(keepsTheLast)}
	}
	filters := func(counts string, most int64) *requestFilters {
		return &requestFilters{Counts: pointer(counts), Most: pointer(most)}
	}
	recorded := recordedFacts{
		stores: asTheVectorsHaveIt,
		values: map[string]valueAnswer{"filters-per-request": filters("filters", 200), "expired-deletion": deletion(9, true)},
		records: map[string]provenance{
			"older-version":       {from: fromSource, note: "src/events.cpp:246-249"},
			"filters-per-request": {from: fromSource, note: "src/apps/relay/RelayIngester.cpp:204"},
			"expired-deletion":    {from: fromRun, note: "the harness job's run"},
		},
	}
	tests := []struct {
		name     string
		id       string
		observed any
		want     []string // what the error says, each part in it; none for a run that agrees
	}{
		{"an answer as recorded", "filters-per-request", filters("filters", 200), nil},
		{"another answer", "filters-per-request", filters("values", 50), []string{"filters-per-request, recorded " +
			"from source (src/apps/relay/RelayIngester.cpp:204), disagrees with this run: it records " +
			`{"counts":"filters","most":200}; this run observed {"counts":"values","most":50}`}},
		{"a deletion sooner than the most recorded", "expired-deletion", deletion(4, true), nil},
		{"a deletion as late as the most recorded", "expired-deletion", deletion(9, true), nil},
		{"a deletion later than the most recorded", "expired-deletion", deletion(10, true), []string{
			"recorded from run (the harness job's run)",
			`this run observed {"deletes":true,"withinSeconds":10,"keepsTheLastWritten":true}`}},
		{"the last written deleted", "expired-deletion", deletion(4, false), []string{`"keepsTheLastWritten":false}`}},
		{"no deletion", "expired-deletion", &expiredDeletion{Deletes: pointer(false), WithinSeconds: pointer[int64](0),
			KeepsTheLastWritten: pointer(false)}, []string{
			`this run observed {"deletes":false,"withinSeconds":0,"keepsTheLastWritten":false}`}},
		{"an answer the facts file can't hold", "filters-per-request", filters("filters", 0), []string{
			"filters-per-request: an answer the facts file can't hold: $.most: a value the answer can't take"}},
		{"a fact not yet recorded", "filter-items", &filterItems{Capped: pointer(true), Per: pointer("field"),
			Bytes: pointer[int64](65535)}, []string{"filter-items is unknown in testdata/strfry-facts.json; this run " +
			`observed {"capped":true,"per":"field","bytes":65535}`}},
		{"every case as recorded", "older-version", asTheVectorsHaveIt, nil},
		{"a case otherwise", "older-version", keptTheOlder, []string{"older-version, recorded from source " +
			"(src/events.cpp:246-249), disagrees with this run: " + refused + `: it records {"answers":[{"accepted":` +
			`true,"message":""},{"accepted":false,"message":"replaced: have newer event"}],"stored":[0]}; this run ` +
			`observed {"answers":[{"accepted":true,"message":""},{"accepted":false,"message":"replaced: have newer ` +
			`event"}],"stored":[1]}`, `; of every case, this run observed {"a-tie-keeps-the-lower-id-that-comes-later":`,
			`"` + refused + `":{"answers":[{"accepted":true,"message":""},{"accepted":false,"message":"replaced: ` +
				`have newer event"}],"stored":[1]}`}},
		{"nothing served", "older-version", servedNothing, []string{`"stored":[]}`}},
		{"a case unobserved", "older-version", oneUnseen, []string{"older-version: " + refused + ": not observed"}},
		{"a case the fact doesn't record", "older-version", oneMore, []string{
			"older-version: ephemeral-is-never-kept: a case the fact doesn't record"}},
		{"a store fact not yet recorded", "deletion-by-address", outcomesOf("deletion-by-address"), []string{
			"deletion-by-address is unknown in testdata/strfry-facts.json; this run observed " +
				`{"a-deletion-by-address-takes-the-versions-up-to-its-date":{"answers":`}},
		{"an answer of another fact", "filters-per-request", &filterItems{}, []string{
			"filters-per-request: an observation of *harness.filterItems, not of the fact's answer"}},
		{"outcomes for a fact that isn't a store fact", "filters-per-request", asTheVectorsHaveIt, []string{
			"filters-per-request: an observation of map[string]harness.storeOutcome, not of the fact's answer"}},
		{"an answer for a store fact", "older-version", filters("filters", 200), []string{
			"older-version: an observation of *harness.requestFilters, not of strfry's outcome of each case"}},
		{"a fact the harness doesn't pin", "ephemeral", filters("filters", 200), []string{
			"ephemeral isn't a fact the harness pins"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			err := recorded.judge(test.id, test.observed)
			if test.want == nil {
				if err != nil {
					t.Errorf("got %v, want the run to agree", err)
				}
				return
			}
			if err == nil {
				t.Fatalf("got no error, want one saying %q", test.want)
			}
			for _, want := range test.want {
				if !strings.Contains(err.Error(), want) {
					t.Errorf("got %q\nwant it to say %q", err, want)
				}
			}
		})
	}
}
