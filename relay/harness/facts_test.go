package harness

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"os"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The facts file. testdata/strfry-facts.json records what the release of strfry the harness pins does where the
// module's fakes and the kit's store-rules vectors stand in for a relay, so a fake or a vector that disagrees with the
// real relay fails a test here. It reads
//
//	{"v": 1, "strfry": {"version": "1.1.3", "commit": "<its full ID>"},
//	 "facts": {"<id>": {"from": "source", "note": "<where it was read>", "answer": <its answer>}, "<id>": null}}
//
// strfry names the release the facts were recorded from, which is the one Dockerfile.strfry pins (Pinned), so a new
// release can't carry an old one's facts. facts gives every fact the harness pins, by its ID, each once: null while its
// answer is unknown, or else its record, which says how its answer was found. "from" is "source" for an answer read
// from strfry's source at the release's commit, whose note names each file and line it was read from, or "run" for an
// answer a run of the fact's tagged test observed, whose note names the run. Each run of a fact's tagged test checks
// the record, and fails, giving what it observed, while the fact is unknown or the run disagrees (judge).
//
// A store fact's answer is strfry's outcome of each store-rules case it names, by the case's name: its answer to each
// step's event, in order, and the steps whose events it serves at the case's date, each by its index in the case's
// steps (the first step that sent the event), in the order it serves them; so an outcome recorded from events dated
// afresh, as a relay that reads its own clock needs, still names the case's steps. Any other fact's answer is an
// object of its own, every key of it given.

// factsPath is the facts file, from the package's folder, where its tests run.
const factsPath = "testdata/strfry-facts.json"

// factsVersion is the version of the facts file's format, its "v".
const factsVersion = 1

// The problems a facts file can have beyond strict's, as its refusals name them.
const (
	missing            strict.Problem = "missing"
	unsupportedVersion strict.Problem = "a version this reader doesn't read"
	anotherRelease     strict.Problem = "another release than Dockerfile.strfry pins"
	unknownFact        strict.Problem = "a fact the harness doesn't pin"
	unknownCase        strict.Problem = "a case the fact doesn't record"
	noSuchStep         strict.Problem = "a step the case doesn't have"
	repeatedStep       strict.Problem = "a step given twice"
	badValue           strict.Problem = "a value the answer can't take"
)

// fact is one fact the harness pins about strfry: its ID, and what its answer holds. A store fact's answer is strfry's
// outcome of each store-rules case it names; any other fact's is a value of its own, which newAnswer makes to read it
// into.
type fact struct {
	id        string
	cases     []string
	newAnswer func() valueAnswer
}

// valueAnswer is the answer of a fact that isn't a store fact: an object, every key of which it requires, which
// checks what strict can't, once it's read.
type valueAnswer interface {
	check(refusals *strict.Collector, at string)
}

// pinnedFacts lists the facts the harness pins about strfry, as the facts file gives them.
func pinnedFacts() []fact {
	return []fact{
		// Whether strfry import runs the write-policy plugin for each event it imports, and with what sourceType, as
		// approving a held event imports its exact bytes.
		{id: "import-calls-the-plugin", newAnswer: func() valueAnswer { return &pluginCall{} }},
		// How strfry answers an older version of a replaceable or addressable event, and which version it keeps, of
		// two made in one second as well.
		{id: "older-version", cases: []string{
			"replaceable-keeps-the-newest", "replaceable-refuses-an-older-version-after-a-newer-one",
			"addressable-keeps-the-newest-of-each-address", "a-tie-keeps-the-lower-id-that-comes-later",
			"a-tie-refuses-the-higher-id-that-comes-later"}},
		// Whether strfry serves an event its expiration tag (NIP-40) dates at its expiry, whether a version that has
		// expired keeps out an older one, and whether it takes an event that has expired already.
		{id: "expiry", cases: []string{
			"an-expired-event-is-refused", "an-event-is-served-until-its-expiry", "an-expired-event-stays-kept",
			"an-expired-version-keeps-out-an-older-one"}},
		// Whether strfry deletes an expired event from its database by itself, how soon after its expiry, and whether
		// it keeps the event written last.
		{id: "expired-deletion", newAnswer: func() valueAnswer { return &expiredDeletion{} }},
		// What a deletion (NIP-09) that names an address, in an a tag, takes down.
		{id: "deletion-by-address", cases: []string{"a-deletion-by-address-takes-the-versions-up-to-its-date"}},
		// Whether strfry delete --filter, given an address's kind, author and d tag, deletes the address's versions,
		// and whether it keeps them out after.
		{id: "delete-filter-by-address", newAnswer: func() valueAnswer { return &filterDelete{} }},
		// Whether strfry import takes an event dated before the window strfry.conf's rejectEventsOlderThanSeconds
		// gives.
		{id: "import-older-than-the-window", newAnswer: func() valueAnswer { return &olderImport{} }},
		// What strfry.conf's maxReqFilterSize counts, a request's filters or the values they hold, and the most of
		// them a request may hold under the configuration the harness renders.
		{id: "filters-per-request", newAnswer: func() valueAnswer { return &requestFilters{} }},
		// Whether strfry caps the values a request's filters hold, what the cap bounds, and at how many bytes.
		{id: "filter-items", newAnswer: func() valueAnswer { return &filterItems{} }},
	}
}

// pluginCall answers import-calls-the-plugin.
type pluginCall struct {
	// Called is whether strfry import runs the plugin for each event it imports.
	Called *bool `json:"called"`
	// SourceType is the sourceType the plugin is given for an imported event: one the plugin's protocol names when
	// strfry calls it, and "" when it doesn't.
	SourceType *policy.SourceType `json:"sourceType"`
}

func (a *pluginCall) check(refusals *strict.Collector, at string) {
	called := required(refusals, at+".called", a.Called != nil)
	if !required(refusals, at+".sourceType", a.SourceType != nil) || !called {
		return
	}
	named := slices.Contains([]policy.SourceType{policy.SourceIPv4, policy.SourceIPv6, policy.SourceImport,
		policy.SourceStream, policy.SourceSync}, *a.SourceType)
	if *a.Called && !named || !*a.Called && *a.SourceType != "" {
		refusals.Refuse(at+".sourceType", badValue)
	}
}

// expiredDeletion answers expired-deletion.
type expiredDeletion struct {
	// Deletes is whether strfry deletes an expired event from its database by itself.
	Deletes *bool `json:"deletes"`
	// WithinSeconds is the most whole seconds past its expiry strfry keeps an expired event it deletes, one that isn't
	// the event written last, when it deletes them; 0 when it doesn't.
	WithinSeconds *int64 `json:"withinSeconds"`
	// KeepsTheLastWritten is whether strfry keeps the event written to its database last, though it has expired, when
	// it deletes expired events; false when it doesn't delete them.
	KeepsTheLastWritten *bool `json:"keepsTheLastWritten"`
}

func (a *expiredDeletion) check(refusals *strict.Collector, at string) {
	deletes := required(refusals, at+".deletes", a.Deletes != nil)
	if required(refusals, at+".withinSeconds", a.WithinSeconds != nil) && deletes &&
		!isCount(*a.Deletes, *a.WithinSeconds) {
		refusals.Refuse(at+".withinSeconds", badValue)
	}
	if required(refusals, at+".keepsTheLastWritten", a.KeepsTheLastWritten != nil) && deletes && !*a.Deletes &&
		*a.KeepsTheLastWritten {
		refusals.Refuse(at+".keepsTheLastWritten", badValue)
	}
}

// filterDelete answers delete-filter-by-address.
type filterDelete struct {
	// Deletes is whether strfry delete --filter, given an address's kind, author and d tag, deletes its versions.
	Deletes *bool `json:"deletes"`
	// KeepsOut is whether strfry refuses an event it deleted so when it's sent again; false when it deletes none.
	KeepsOut *bool `json:"keepsOut"`
}

func (a *filterDelete) check(refusals *strict.Collector, at string) {
	deletes := required(refusals, at+".deletes", a.Deletes != nil)
	if required(refusals, at+".keepsOut", a.KeepsOut != nil) && deletes && !*a.Deletes && *a.KeepsOut {
		refusals.Refuse(at+".keepsOut", badValue)
	}
}

// olderImport answers import-older-than-the-window.
type olderImport struct {
	// Imported is whether strfry import takes an event dated before the window.
	Imported *bool `json:"imported"`
}

func (a *olderImport) check(refusals *strict.Collector, at string) {
	required(refusals, at+".imported", a.Imported != nil)
}

// requestFilters answers filters-per-request.
type requestFilters struct {
	// Counts is what maxReqFilterSize counts: "filters", a request's filters, or "values", the values they hold.
	Counts *string `json:"counts"`
	// Most is the most of them a request may hold under the configuration the harness renders: at least 1.
	Most *int64 `json:"most"`
}

func (a *requestFilters) check(refusals *strict.Collector, at string) {
	if required(refusals, at+".counts", a.Counts != nil) && *a.Counts != "filters" && *a.Counts != "values" {
		refusals.Refuse(at+".counts", badValue)
	}
	if required(refusals, at+".most", a.Most != nil) && *a.Most < 1 {
		refusals.Refuse(at+".most", badValue)
	}
}

// filterItems answers filter-items.
type filterItems struct {
	// Capped is whether strfry caps the values a request's filters hold.
	Capped *bool `json:"capped"`
	// Per is what the cap bounds, when strfry caps values (capScopes); "" when it doesn't.
	Per *string `json:"per"`
	// Bytes is the most bytes of distinct values the cap lets through, when strfry caps values: at least 1; 0 when it
	// doesn't.
	Bytes *int64 `json:"bytes"`
}

// capScopes are what a cap on a request's values may bound, as filter-items' per names them: each of a filter's
// lists apart (its ids, its authors and each of its tags); a filter's lists together; or a request's filters
// together.
func capScopes() []string {
	return []string{"field", "filter", "request"}
}

func (a *filterItems) check(refusals *strict.Collector, at string) {
	capped := required(refusals, at+".capped", a.Capped != nil)
	if required(refusals, at+".per", a.Per != nil) && capped {
		if *a.Capped && !slices.Contains(capScopes(), *a.Per) || !*a.Capped && *a.Per != "" {
			refusals.Refuse(at+".per", badValue)
		}
	}
	if required(refusals, at+".bytes", a.Bytes != nil) && capped && !isCount(*a.Capped, *a.Bytes) {
		refusals.Refuse(at+".bytes", badValue)
	}
}

// required refuses, with missing, a key an answer must give, and reports whether it's given.
func required(refusals *strict.Collector, at string, given bool) bool {
	if !given {
		refusals.Refuse(at, missing)
	}
	return given
}

// isCount reports whether n counts what a yes or no says: above zero for a yes, and zero for a no.
func isCount(yes bool, n int64) bool {
	return yes && n > 0 || !yes && n == 0
}

// factsFile is the facts file, as its JSON gives it.
type factsFile struct {
	V      int                        `json:"v"`
	Strfry *Release                   `json:"strfry"`
	Facts  map[string]json.RawMessage `json:"facts"`
}

// How a recorded answer was found, as a record's "from" names it.
const (
	// fromSource is an answer read from strfry's source at the release's commit.
	fromSource = "source"
	// fromRun is an answer a run of the fact's tagged test observed.
	fromRun = "run"
)

// factRecord is a fact's record, as the facts file gives it: how its answer was found, where, and the answer.
type factRecord struct {
	From   *string         `json:"from"`
	Note   *string         `json:"note"`
	Answer json.RawMessage `json:"answer"`
}

// provenance is how a recorded answer was found, as its record says: from strfry's source or a run, and where.
type provenance struct {
	from, note string
}

// storeRecord is strfry's outcome of a store-rules case, as the facts file gives it.
type storeRecord struct {
	Answers []storeReply `json:"answers"`
	Stored  []int        `json:"stored"`
}

// storeReply is strfry's answer to one step's event, as the facts file gives it.
type storeReply struct {
	Accepted *bool   `json:"accepted"`
	Message  *string `json:"message"`
}

// storeOutcome is what a relay made of a store-rules case: its answer to each step's event, in order, and the steps
// whose events it serves at the case's date, each by its index in the case's steps, in the order it serves them.
type storeOutcome struct {
	answers []storeAnswer
	stored  []int
}

// MarshalJSON writes the outcome as the facts file records it, a storeRecord, with an empty list as [].
func (o storeOutcome) MarshalJSON() ([]byte, error) {
	record := storeRecord{Answers: []storeReply{}, Stored: append([]int{}, o.stored...)}
	for _, answer := range o.answers {
		record.Answers = append(record.Answers, storeReply{Accepted: &answer.Accepted, Message: &answer.Message})
	}
	return json.Marshal(record)
}

// recordedFacts are the answers a facts file records, read and checked: the outcome of each store-rules case a store
// fact records, by the case's name; each other fact's answer, by its ID; and how each recorded fact's answer was
// found, by its ID, which holds every fact the file records and none it doesn't.
type recordedFacts struct {
	stores  map[string]storeOutcome
	values  map[string]valueAnswer
	records map[string]provenance
}

// readFacts reads a facts file strictly, for the facts the harness pins on pinned, the release Dockerfile.strfry pins.
// It refuses, with strict.Errors listing every refusal at its JSON path, a file strict refuses; one of another
// version or another release; one that leaves out a fact the harness pins, or gives one it doesn't; a record that
// doesn't say how its answer was found, from strfry's source or a run, gives no note of where, or gives no answer; a
// store fact's answer that leaves out a case of the fact's, gives another, or names a step its case's answers don't;
// and any other fact's answer that leaves out a key or gives a value it can't take.
func readFacts(data []byte, pinned Release) (recordedFacts, error) {
	var file factsFile
	if err := strict.DecodeFile(data, &file); err != nil {
		return recordedFacts{}, err
	}
	var refusals strict.Collector
	if file.V != factsVersion {
		refusals.Refuse("$.v", unsupportedVersion)
	}
	switch {
	case file.Strfry == nil:
		refusals.Refuse("$.strfry", missing)
	case *file.Strfry != pinned:
		refusals.Refuse("$.strfry", anotherRelease)
	}
	recorded := recordedFacts{stores: map[string]storeOutcome{}, values: map[string]valueAnswer{},
		records: map[string]provenance{}}
	facts := pinnedFacts()
	if file.Facts == nil {
		refusals.Refuse("$.facts", missing)
	}
	for _, id := range slices.Sorted(maps.Keys(file.Facts)) {
		if !slices.ContainsFunc(facts, func(f fact) bool { return f.id == id }) {
			refusals.Refuse(factPath(id), unknownFact)
		}
	}
	for _, f := range facts {
		answer, given := file.Facts[f.id]
		switch {
		case file.Facts == nil:
		case !given:
			refusals.Refuse(factPath(f.id), missing)
		case string(answer) != "null":
			f.readRecord(answer, &refusals, &recorded)
		}
	}
	if err := refusals.Err(); err != nil {
		return recordedFacts{}, err
	}
	return recorded, nil
}

// readRecord reads the fact's record into recorded, or records its refusals at the fact's path.
func (f fact) readRecord(raw json.RawMessage, refusals *strict.Collector, recorded *recordedFacts) {
	at := factPath(f.id)
	var record factRecord
	if err := strict.Decode(raw, &record); err != nil {
		refuseUnder(refusals, at, err)
		return
	}
	switch {
	case record.From == nil:
		refusals.Refuse(at+".from", missing)
	case *record.From != fromSource && *record.From != fromRun:
		refusals.Refuse(at+".from", badValue)
	}
	switch {
	case record.Note == nil:
		refusals.Refuse(at+".note", missing)
	case strings.TrimSpace(*record.Note) == "":
		refusals.Refuse(at+".note", badValue)
	}
	if len(record.Answer) == 0 || string(record.Answer) == "null" {
		refusals.Refuse(at+".answer", missing)
		return
	}
	f.read(record.Answer, refusals, recorded, at+".answer")
	if record.From != nil && record.Note != nil {
		recorded.records[f.id] = provenance{from: *record.From, note: *record.Note}
	}
}

// read reads the fact's answer, at its path, into recorded, or records its refusals there.
func (f fact) read(answer json.RawMessage, refusals *strict.Collector, recorded *recordedFacts, at string) {
	if f.cases == nil {
		value := f.newAnswer()
		if err := strict.Decode(answer, value); err != nil {
			refuseUnder(refusals, at, err)
			return
		}
		value.check(refusals, at)
		recorded.values[f.id] = value
		return
	}
	var records map[string]storeRecord
	if err := strict.Decode(answer, &records); err != nil {
		refuseUnder(refusals, at, err)
		return
	}
	for _, name := range slices.Sorted(maps.Keys(records)) {
		if !slices.Contains(f.cases, name) {
			refusals.Refuse(at+keyStep(name), unknownCase)
		}
	}
	for _, name := range f.cases {
		record, given := records[name]
		if !given {
			refusals.Refuse(at+keyStep(name), missing)
			continue
		}
		if outcome, isWhole := record.read(refusals, at+keyStep(name)); isWhole {
			recorded.stores[name] = outcome
		}
	}
}

// read checks the record, at its path, and gives the outcome it records, and whether it records a whole one.
func (r storeRecord) read(refusals *strict.Collector, at string) (storeOutcome, bool) {
	isWhole := true
	refuse := func(path string, problem strict.Problem) {
		refusals.Refuse(path, problem)
		isWhole = false
	}
	if len(r.Answers) == 0 {
		refuse(at+".answers", missing)
	}
	outcome := storeOutcome{stored: r.Stored}
	for index, reply := range r.Answers {
		path := at + ".answers" + indexStep(index)
		if reply.Accepted == nil {
			refuse(path+".accepted", missing)
		}
		if reply.Message == nil {
			refuse(path+".message", missing)
		}
		if reply.Accepted != nil && reply.Message != nil {
			outcome.answers = append(outcome.answers, storeAnswer{Accepted: *reply.Accepted, Message: *reply.Message})
		}
	}
	if r.Stored == nil {
		refuse(at+".stored", missing)
	}
	for index, step := range r.Stored {
		switch {
		case step < 0 || step >= len(r.Answers):
			refuse(at+".stored"+indexStep(index), noSuchStep)
		case slices.Contains(r.Stored[:index], step):
			refuse(at+".stored"+indexStep(index), repeatedStep)
		}
	}
	return outcome, isWhole
}

// factPath is the JSON path of the fact with the ID given.
func factPath(id string) string {
	return "$.facts" + keyStep(id)
}

// keyStep is the step of a JSON path to an object's key, as strict writes one: after a dot, for a plain word of ASCII
// letters, digits and underscores that doesn't start with a digit; quoted in brackets, for any other.
func keyStep(key string) string {
	isWord := key != "" && (key[0] < '0' || key[0] > '9')
	for _, c := range []byte(key) {
		isWord = isWord && (c == '_' || c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9')
	}
	if isWord {
		return "." + key
	}
	return "[" + strconv.QuoteToASCII(key) + "]"
}

// casesOf gives the store-rules cases the store fact with the ID given records.
func casesOf(id string) []string {
	facts := pinnedFacts()
	return facts[slices.IndexFunc(facts, func(f fact) bool { return f.id == id })].cases
}

// indexStep is the step of a JSON path to an array's value.
func indexStep(index int) string {
	return "[" + strconv.Itoa(index) + "]"
}

// refuseUnder records the refusals of err, a strict.Errors from a value read on its own, under at, the value's path.
func refuseUnder(refusals *strict.Collector, at string, err error) {
	var inner strict.Errors
	if !errors.As(err, &inner) {
		refusals.Refuse(at, strict.ValueRefused)
		return
	}
	for _, refusal := range inner {
		refusals.Refuse(at+strings.TrimPrefix(refusal.Path, "$"), refusal.Problem)
	}
}

// readFactsFile reads the package's facts file, for the release Dockerfile.strfry pins, failing the test when it
// can't.
func readFactsFile(t *testing.T) recordedFacts {
	t.Helper()
	pinned, err := Pinned()
	if err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(factsPath)
	if err != nil {
		t.Fatal(err)
	}
	recorded, err := readFacts(data, pinned)
	if err != nil {
		t.Fatalf("%s: %v", factsPath, err)
	}
	return recorded
}

// deletion is a deletion's kind (NIP-09).
const deletion nostr.Kind = 5

// fakeProblems replays the steps of each store case recorded that followtest's fake models, on a new fake each, and
// gives each case where the steps whose events the fake serves differ from those strfry serves. The fake models a
// case with no deletion and no expiration tag, as it keeps neither. A case the vectors don't hold is vectorProblems'
// to name.
func fakeProblems(recorded recordedFacts, cases map[string]storeCase) []string {
	var problems []string
	for _, name := range slices.Sorted(maps.Keys(recorded.stores)) {
		c, held := cases[name]
		if !held || !c.isModelled() {
			continue
		}
		fake := followtest.NewSource()
		for _, step := range c.input.Steps {
			fake.Publish(step.Event)
		}
		served, err := servedSteps(fake, c)
		if err != nil {
			problems = append(problems, fmt.Sprintf("%s: the fake: %v", name, err))
			continue
		}
		if strfry := recorded.stores[name].stored; !slices.Equal(served, strfry) {
			problems = append(problems, fmt.Sprintf("%s: the fake serves steps %v, and strfry %v", name, served, strfry))
		}
	}
	return problems
}

// servedSteps reads the events the fake serves a stored read with no filter, and gives the steps of c that sent them,
// in the order it serves them.
func servedSteps(fake *followtest.Source, c storeCase) ([]int, error) {
	events, err := fake.Events(context.Background(), nostr.Filter{}, false)
	if err != nil {
		return nil, err
	}
	var ids []string
	for e, err := range events {
		if err != nil {
			return nil, err
		}
		ids = append(ids, e.ID)
	}
	return c.steps(ids)
}

func TestTheFactsFileReadsStrictly(t *testing.T) {
	readFactsFile(t)
}

func TestTheFakeAgreesWithEachRecordedFact(t *testing.T) {
	if problems := fakeProblems(readFactsFile(t), storeCases(t)); len(problems) > 0 {
		t.Errorf("followtest's fake disagrees with what strfry was recorded doing:\n%s", strings.Join(problems, "\n"))
	}
}

func TestFakeProblemsNamesEachCaseTheFakeDisagreesOn(t *testing.T) {
	cases := storeCases(t)
	agreeing := func(name string) storeOutcome {
		outcome, err := cases[name].outcome()
		if err != nil {
			t.Fatal(err)
		}
		return outcome
	}
	keptTheOlder := agreeing("replaceable-refuses-an-older-version-after-a-newer-one")
	keptTheOlder.stored = []int{1}
	keptBoth := agreeing("a-tie-keeps-the-lower-id-that-comes-later")
	keptBoth.stored = []int{0, 1}
	goneAtExpiry := agreeing("an-expired-event-stays-kept")
	goneAtExpiry.stored = []int{}
	olderVersion := map[string]storeOutcome{}
	for _, name := range casesOf("older-version") {
		olderVersion[name] = agreeing(name)
	}
	tests := []struct {
		name   string
		stores map[string]storeOutcome
		want   []string
	}{
		{"none recorded", nil, nil},
		{"every case of a fact the fake models, as the vectors have it", olderVersion, nil},
		{"strfry keeping the older version", map[string]storeOutcome{
			"replaceable-refuses-an-older-version-after-a-newer-one": keptTheOlder},
			[]string{"replaceable-refuses-an-older-version-after-a-newer-one: the fake serves steps [0], and strfry [1]"}},
		{"strfry keeping both of a tie", map[string]storeOutcome{"a-tie-keeps-the-lower-id-that-comes-later": keptBoth},
			[]string{"a-tie-keeps-the-lower-id-that-comes-later: the fake serves steps [1], and strfry [0 1]"}},
		{"a case with an expiry, which the fake doesn't model", map[string]storeOutcome{
			"an-expired-event-stays-kept": goneAtExpiry}, nil},
		{"a case the vectors don't hold", map[string]storeOutcome{"a-case-of-another-kit": keptTheOlder}, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got := fakeProblems(recordedFacts{stores: test.stores}, cases)
			if !slices.Equal(got, test.want) {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

// leftOut is a key a fixture leaves out of the facts file.
type leftOut struct{}

// recordOf is a fact's record, as the facts file gives it, of answer read from strfry's source.
func recordOf(answer any) map[string]any {
	return map[string]any{"from": "source", "note": "src/example.cpp:1", "answer": answer}
}

// recordsOf gives each answer of answers, by its fact's ID, as recordOf records it.
func recordsOf(answers map[string]any) map[string]any {
	records := map[string]any{}
	for id, answer := range answers {
		records[id] = recordOf(answer)
	}
	return records
}

func TestReadFactsTakesWhatTheSchemaGivesAndNothingElse(t *testing.T) {
	pinned := Release{Version: "1.1.3", Commit: "16c00df04e264f4d68db5e10a48127f015c7824b"}
	twoSteps := map[string]any{"answers": []any{map[string]any{"accepted": true, "message": ""},
		map[string]any{"accepted": false, "message": "replaced: have newer event"}}, "stored": []int{0}}
	olderVersion := map[string]any{}
	for _, name := range casesOf("older-version") {
		olderVersion[name] = twoSteps
	}
	withCase := func(name string, record any) map[string]any {
		answer := maps.Clone(olderVersion)
		if _, isLeftOut := record.(leftOut); isLeftOut {
			delete(answer, name)
		} else {
			answer[name] = record
		}
		return recordOf(answer)
	}
	withKey := func(key string, value any) map[string]any {
		record := recordOf(map[string]any{"imported": true})
		if _, isLeftOut := value.(leftOut); isLeftOut {
			delete(record, key)
		} else {
			record[key] = value
		}
		return map[string]any{"import-older-than-the-window": record}
	}
	values := map[string]any{
		"import-calls-the-plugin":      map[string]any{"called": true, "sourceType": "Import"},
		"expired-deletion":             map[string]any{"deletes": true, "withinSeconds": 9, "keepsTheLastWritten": true},
		"delete-filter-by-address":     map[string]any{"deletes": true, "keepsOut": false},
		"import-older-than-the-window": map[string]any{"imported": true},
		"filters-per-request":          map[string]any{"counts": "filters", "most": 200},
		"filter-items":                 map[string]any{"capped": true, "per": "field", "bytes": 65535},
	}
	const olderPath = `$.facts["older-version"].answer["replaceable-keeps-the-newest"]`
	const windowPath = `$.facts["import-older-than-the-window"]`
	tests := []struct {
		name     string
		top      map[string]any // keys of the file's top level to set, or leave out
		facts    map[string]any // facts to record, or leave out
		raw      string         // the file itself, where the fixture is no JSON a map can give
		wantPath string         // the refusal's path, or "" for none
		want     strict.Problem
	}{
		{"every fact unknown", nil, nil, "", "", ""},
		{"an older version recorded", nil, map[string]any{"older-version": recordOf(olderVersion)}, "", "", ""},
		{"every other fact recorded", nil, recordsOf(values), "", "", ""},
		{"a plugin strfry doesn't call", nil, recordsOf(map[string]any{
			"import-calls-the-plugin": map[string]any{"called": false, "sourceType": ""}}), "", "", ""},
		{"an answer a run observed", nil, withKey("from", "run"), "", "", ""},
		{"strfry deleting no expired event, so keeping every one", nil, recordsOf(map[string]any{
			"expired-deletion": map[string]any{"deletes": false, "withinSeconds": 0, "keepsTheLastWritten": false}}),
			"", "", ""},
		{"no cap on a request's values", nil, recordsOf(map[string]any{
			"filter-items": map[string]any{"capped": false, "per": "", "bytes": 0}}), "", "", ""},
		{"a record that doesn't say how its answer was found", nil, withKey("from", leftOut{}), "", windowPath + ".from",
			missing},
		{"an answer found another way", nil, withKey("from", "guess"), "", windowPath + ".from", badValue},
		{"a record without its note", nil, withKey("note", leftOut{}), "", windowPath + ".note", missing},
		{"a record whose note says nothing", nil, withKey("note", " "), "", windowPath + ".note", badValue},
		{"a record without its answer", nil, withKey("answer", leftOut{}), "", windowPath + ".answer", missing},
		{"a record whose answer is null", nil, withKey("answer", nil), "", windowPath + ".answer", missing},
		{"a record with a key it doesn't have", nil, withKey("recordedAt", "noon"), "", windowPath + ".recordedAt",
			strict.UnknownKey},
		{"an answer without the record around it", nil, map[string]any{
			"import-older-than-the-window": map[string]any{"imported": true}}, "", windowPath + ".imported",
			strict.UnknownKey},
		{"no v", map[string]any{"v": leftOut{}}, nil, "", "$", strict.MissingVersion},
		{"another version", map[string]any{"v": 2}, nil, "", "$.v", unsupportedVersion},
		{"a key the file doesn't have", map[string]any{"recordedBy": "a run"}, nil, "", "$.recordedBy",
			strict.UnknownKey},
		{"no release", map[string]any{"strfry": leftOut{}}, nil, "", "$.strfry", missing},
		{"another release", map[string]any{"strfry": Release{Version: "1.1.3", Commit: strings.Repeat("a", 40)}}, nil,
			"", "$.strfry", anotherRelease},
		{"no facts", map[string]any{"facts": leftOut{}}, nil, "", "$.facts", missing},
		{"a fact left out", nil, map[string]any{"expiry": leftOut{}}, "", "$.facts.expiry", missing},
		{"a fact the harness doesn't pin", nil, map[string]any{"ephemeral": nil}, "", "$.facts.ephemeral",
			unknownFact},
		{"a fact given twice", nil, nil, `{"v":1,"strfry":{"version":"1.1.3","commit":"` + pinned.Commit +
			`"},"facts":{"expiry":null,"expiry":null}}`, "$.facts.expiry", strict.DuplicateKey},
		{"a store fact without one of its cases", nil, map[string]any{
			"older-version": withCase("replaceable-keeps-the-newest", leftOut{})}, "", olderPath, missing},
		{"a store fact with a case of another fact's", nil, map[string]any{
			"older-version": withCase("an-expired-event-is-refused", twoSteps)}, "",
			`$.facts["older-version"].answer["an-expired-event-is-refused"]`, unknownCase},
		{"a case with no answers", nil, map[string]any{"older-version": withCase("replaceable-keeps-the-newest",
			map[string]any{"answers": []any{}, "stored": []int{}})}, "", olderPath + ".answers", missing},
		{"an answer without its message", nil, map[string]any{"older-version": withCase("replaceable-keeps-the-newest",
			map[string]any{"answers": []any{map[string]any{"accepted": true}}, "stored": []int{}})}, "",
			olderPath + ".answers[0].message", missing},
		{"a case without what it serves", nil, map[string]any{"older-version": withCase("replaceable-keeps-the-newest",
			map[string]any{"answers": twoSteps["answers"]})}, "", olderPath + ".stored", missing},
		{"a step the case doesn't have", nil, map[string]any{"older-version": withCase("replaceable-keeps-the-newest",
			map[string]any{"answers": twoSteps["answers"], "stored": []int{2}})}, "", olderPath + ".stored[0]",
			noSuchStep},
		{"a step served twice", nil, map[string]any{"older-version": withCase("replaceable-keeps-the-newest",
			map[string]any{"answers": twoSteps["answers"], "stored": []int{1, 1}})}, "", olderPath + ".stored[1]",
			repeatedStep},
		{"an answer with a key it doesn't have", nil, recordsOf(map[string]any{
			"filter-items": map[string]any{"capped": false, "per": "", "bytes": 0, "tried": 400}}), "",
			`$.facts["filter-items"].answer.tried`, strict.UnknownKey},
		{"an answer of the wrong type", nil, withKey("answer", map[string]any{"imported": "yes"}), "",
			windowPath + ".answer.imported", strict.WrongType},
		{"an answer without one of its keys", nil, recordsOf(map[string]any{
			"delete-filter-by-address": map[string]any{"deletes": true}}), "",
			`$.facts["delete-filter-by-address"].answer.keepsOut`, missing},
		{"a source type for a plugin strfry doesn't call", nil, recordsOf(map[string]any{
			"import-calls-the-plugin": map[string]any{"called": false, "sourceType": "Import"}}), "",
			`$.facts["import-calls-the-plugin"].answer.sourceType`, badValue},
		{"a source type the protocol doesn't name", nil, recordsOf(map[string]any{
			"import-calls-the-plugin": map[string]any{"called": true, "sourceType": "import"}}), "",
			`$.facts["import-calls-the-plugin"].answer.sourceType`, badValue},
		{"a deletion found within no time", nil, recordsOf(map[string]any{
			"expired-deletion": map[string]any{"deletes": true, "withinSeconds": 0, "keepsTheLastWritten": true}}), "",
			`$.facts["expired-deletion"].answer.withinSeconds`, badValue},
		{"a sweep's keeping told of where strfry deletes nothing", nil, recordsOf(map[string]any{
			"expired-deletion": map[string]any{"deletes": false, "withinSeconds": 0, "keepsTheLastWritten": true}}), "",
			`$.facts["expired-deletion"].answer.keepsTheLastWritten`, badValue},
		{"a deletion without whether strfry keeps the last written", nil, recordsOf(map[string]any{
			"expired-deletion": map[string]any{"deletes": true, "withinSeconds": 9}}), "",
			`$.facts["expired-deletion"].answer.keepsTheLastWritten`, missing},
		{"a deleted address kept out where nothing is deleted", nil, recordsOf(map[string]any{
			"delete-filter-by-address": map[string]any{"deletes": false, "keepsOut": true}}), "",
			`$.facts["delete-filter-by-address"].answer.keepsOut`, badValue},
		{"a count of what maxReqFilterSize doesn't count", nil, recordsOf(map[string]any{
			"filters-per-request": map[string]any{"counts": "bytes", "most": 200}}), "",
			`$.facts["filters-per-request"].answer.counts`, badValue},
		{"a cap on no bytes", nil, recordsOf(map[string]any{
			"filter-items": map[string]any{"capped": true, "per": "field", "bytes": 0}}), "",
			`$.facts["filter-items"].answer.bytes`, badValue},
		{"a cap that bounds nothing", nil, recordsOf(map[string]any{
			"filter-items": map[string]any{"capped": true, "per": "", "bytes": 65535}}), "",
			`$.facts["filter-items"].answer.per`, badValue},
		{"a cap on what a request doesn't hold", nil, recordsOf(map[string]any{
			"filter-items": map[string]any{"capped": true, "per": "subscription", "bytes": 65535}}), "",
			`$.facts["filter-items"].answer.per`, badValue},
		{"what no cap bounds", nil, recordsOf(map[string]any{
			"filter-items": map[string]any{"capped": false, "per": "field", "bytes": 0}}), "",
			`$.facts["filter-items"].answer.per`, badValue},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			data := []byte(test.raw)
			if test.raw == "" {
				data = factsDocument(t, pinned, test.top, test.facts)
			}
			_, err := readFacts(data, pinned)
			if test.wantPath == "" {
				if err != nil {
					t.Fatalf("got %v, want the file read", err)
				}
				return
			}
			var refusals strict.Errors
			if !errors.As(err, &refusals) ||
				!slices.Contains(refusals, strict.Error{Path: test.wantPath, Problem: test.want}) {
				t.Errorf("got %v, want %s: %s", err, test.wantPath, test.want)
			}
		})
	}
}

// factsDocument is a facts file for release with every fact unknown, as JSON, but for the keys of its top level top
// sets and the facts facts records: each set to its value, or left out where it's leftOut.
func factsDocument(t *testing.T, release Release, top, facts map[string]any) []byte {
	t.Helper()
	recorded := map[string]any{}
	for _, f := range pinnedFacts() {
		recorded[f.id] = nil
	}
	document := map[string]any{"v": factsVersion, "strfry": release, "facts": recorded}
	for _, edit := range []struct{ to, from map[string]any }{{recorded, facts}, {document, top}} {
		for key, value := range edit.from {
			if _, isLeftOut := value.(leftOut); isLeftOut {
				delete(edit.to, key)
			} else {
				edit.to[key] = value
			}
		}
	}
	data, err := json.Marshal(document)
	if err != nil {
		t.Fatal(err)
	}
	return data
}
