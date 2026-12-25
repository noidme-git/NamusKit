package cases_test

import (
	"encoding/json"
	"errors"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// Public values the subjects name: NIP-19's sample key, an event ID made with it, and the SHA-256 of no bytes.
const (
	sampleKey     = "7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e"
	sampleEventID = "eeaf6019d3539958822e623fa80fea5459003a6d9bfbf79014b01fd9bb11d46b"
	sampleBlob    = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
)

// at is a time in whole seconds since 1970, in UTC, as a case reads its times back.
func at(seconds int64) time.Time {
	return time.Unix(seconds, 0).UTC()
}

// fullCase gives every field a case may hold.
func fullCase() cases.Case {
	return cases.Case{
		ID:       "report-1",
		Kind:     cases.Report,
		Subject:  cases.Subject{Type: cases.SubjectEvent, Value: sampleEventID},
		Reason:   "spam",
		Class:    "complaints",
		Reporter: "sealed:r1",
		Evidence: []cases.SealedRef{"sealed:e1", "sealed:e2"},
		Due:      cases.Due{Acknowledge: at(1_800_086_400), Resolve: at(1_800_129_600)},
		Trail: []cases.Step{
			{State: cases.Received, At: at(1_800_000_000)},
			{State: cases.Acknowledged, At: at(1_800_000_060)},
		},
	}
}

// fullCaseJSON is fullCase as a case is written, worked out by hand.
const fullCaseJSON = `{"id":"report-1","kind":"report","subject":{"type":"event","value":"` + sampleEventID + `"},` +
	`"reason":"spam","class":"complaints","reporter":"sealed:r1","evidence":["sealed:e1","sealed:e2"],` +
	`"due":{"acknowledge":1800086400,"resolve":1800129600},` +
	`"trail":[{"state":"received","at":1800000000},{"state":"acknowledged","at":1800000060}]}`

// minimalCase gives only what every case must: an ID, a kind and a trail.
const minimalCase = `{"id":"g-1","kind":"grievance","trail":[{"state":"received","at":1800000000}]}`

func TestCaseIsWrittenAsItsJSON(t *testing.T) {
	data, err := json.Marshal(fullCase())
	if err != nil {
		t.Fatalf("Marshal: %v", err)
	}
	if string(data) != fullCaseJSON {
		t.Errorf("Marshal:\n got %s\nwant %s", data, fullCaseJSON)
	}
}

func TestCaseRoundTripsStrictly(t *testing.T) {
	withSubject := func(subjectType cases.SubjectType, value string) cases.Case {
		c := fullCase()
		c.Subject = cases.Subject{Type: subjectType, Value: value}
		return c
	}
	tests := []struct {
		name string
		c    cases.Case
	}{
		{"every field", fullCase()},
		{"only what a case must give", cases.Case{ID: "g-1", Kind: cases.Grievance,
			Trail: []cases.Step{{State: cases.Received, At: at(1_800_000_000)}}}},
		{"an address", withSubject(cases.SubjectAddress, "30402:"+sampleKey+":listing-1")},
		{"a blob", withSubject(cases.SubjectBlob, sampleBlob)},
		{"a key", withSubject(cases.SubjectKey, sampleKey)},
		{"an ID of 128 bytes", func() cases.Case { c := fullCase(); c.ID = strings.Repeat("a", 128); return c }()},
		{"an ID in another script", func() cases.Case { c := fullCase(); c.ID = "रिपोर्ट-1"; return c }()},
		{"only a resolve clock", func() cases.Case { c := fullCase(); c.Due.Acknowledge = time.Time{}; return c }()},
	}
	for _, kind := range []cases.Kind{cases.Report, cases.Grievance, cases.Rights, cases.Order, cases.Appeal,
		cases.Incident} {
		c := fullCase()
		c.Kind = kind
		tests = append(tests, struct {
			name string
			c    cases.Case
		}{"kind " + string(kind), c})
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			data, err := json.Marshal(test.c)
			if err != nil {
				t.Fatalf("Marshal: %v", err)
			}
			testkit.CheckSeeds(t, "FuzzParseCase", data)
			got, err := cases.ParseCase(data)
			if err != nil {
				t.Fatalf("ParseCase(%s): %v", data, err)
			}
			if !reflect.DeepEqual(got, test.c) {
				t.Errorf("ParseCase(Marshal(c)):\n got %#v\nwant %#v", got, test.c)
			}
			var held struct {
				Case cases.Case `json:"case"`
			}
			if err := strict.Decode([]byte(`{"case":`+string(data)+`}`), &held); err != nil {
				t.Fatalf("strict.Decode: %v", err)
			}
			if !reflect.DeepEqual(held.Case, test.c) {
				t.Errorf("strict.Decode:\n got %#v\nwant %#v", held.Case, test.c)
			}
		})
	}
}

func TestCaseOpenedAndState(t *testing.T) {
	c := fullCase()
	if !c.Opened().Equal(at(1_800_000_000)) {
		t.Errorf("Opened: %v, want the trail's first step's time", c.Opened())
	}
	if c.State() != cases.Acknowledged {
		t.Errorf("State: %v, want the trail's last step's state", c.State())
	}
}

// edit is doc with its first old replaced by replacement.
func edit(doc, old, replacement string) string {
	return strings.Replace(doc, old, replacement, 1)
}

func TestParseCaseIsStrict(t *testing.T) {
	refused := func(path string, problem strict.Problem) strict.Errors {
		return strict.Errors{{Path: path, Problem: problem}}
	}
	subject := `"subject":{"type":"event","value":"` + sampleEventID + `"}`
	tests := []struct {
		name string
		raw  string
		want strict.Errors // nil: the case is read
	}{
		{"every field", fullCaseJSON, nil},
		{"only what a case must give", minimalCase, nil},
		{"an unknown key", edit(minimalCase, `"kind"`, `"state":"received","kind"`),
			refused("$.state", strict.UnknownKey)},
		{"a key in another case", edit(minimalCase, `"kind"`, `"Kind"`), refused("$.Kind", strict.KeyInAnotherCase)},
		{"a key given twice", edit(minimalCase, `"kind"`, `"id":"g-2","kind"`), refused("$.id", strict.DuplicateKey)},
		{"no ID", edit(minimalCase, `"id":"g-1",`, ``), refused("$.id", cases.NoValue)},
		{"a null ID", edit(minimalCase, `"g-1"`, `null`), refused("$.id", cases.NoValue)},
		{"an empty ID", edit(minimalCase, `"g-1"`, `""`), refused("$.id", cases.BadIdentifier)},
		{"an ID over 128 bytes", edit(minimalCase, `"g-1"`, `"`+strings.Repeat("a", 129)+`"`),
			refused("$.id", cases.BadIdentifier)},
		{"no kind", edit(minimalCase, `"kind":"grievance",`, ``), refused("$.kind", cases.NoValue)},
		{"an unknown kind", edit(minimalCase, `"grievance"`, `"complaint"`), refused("$.kind", cases.BadKind)},
		{"a kind in capitals", edit(minimalCase, `"grievance"`, `"Grievance"`), refused("$.kind", cases.BadKind)},
		{"a report with no subject", edit(fullCaseJSON, subject+",", ``), refused("$.subject", cases.NoValue)},
		{"a report with no reason", edit(fullCaseJSON, `"reason":"spam",`, ``), refused("$.reason", cases.NoValue)},
		{"a subject of an unknown type", edit(fullCaseJSON, `"type":"event"`, `"type":"listing"`),
			refused("$.subject.type", cases.BadSubject)},
		{"a subject with no type", edit(fullCaseJSON, `"type":"event",`, ``),
			refused("$.subject.type", cases.NoValue)},
		{"a subject with no value", edit(fullCaseJSON, `,"value":"`+sampleEventID+`"`, ``),
			refused("$.subject.value", cases.NoValue)},
		{"an event's ID in capitals", edit(fullCaseJSON, sampleEventID, strings.ToUpper(sampleEventID)),
			refused("$.subject.value", cases.BadSubject)},
		{"an event's ID too short", edit(fullCaseJSON, sampleEventID, sampleEventID[:63]),
			refused("$.subject.value", cases.BadSubject)},
		{"a blob that isn't hex", edit(edit(fullCaseJSON, `"event"`, `"blob"`), sampleEventID,
			strings.Repeat("g", 64)), refused("$.subject.value", cases.BadSubject)},
		{"a key that's an address", edit(edit(fullCaseJSON, `"event"`, `"key"`), sampleEventID,
			"30402:"+sampleKey+":x"), refused("$.subject.value", cases.BadSubject)},
		{"an address no event has", edit(edit(fullCaseJSON, `"event"`, `"address"`), sampleEventID,
			"1:"+sampleKey+":x"), refused("$.subject.value", cases.BadSubject)},
		{"an empty reason", edit(fullCaseJSON, `"spam"`, `""`), refused("$.reason", cases.BadIdentifier)},
		{"an empty class", edit(fullCaseJSON, `"complaints"`, `""`), refused("$.class", cases.BadIdentifier)},
		{"an empty reporter", edit(fullCaseJSON, `"sealed:r1"`, `""`), refused("$.reporter", cases.BadRef)},
		{"a reporter's contact in place of a reference", edit(fullCaseJSON, `"sealed:r1"`, `"a@example.com"`),
			refused("$.reporter", cases.BadRef)},
		{"an evidence list with nothing in it", edit(fullCaseJSON, `["sealed:e1","sealed:e2"]`, `[]`),
			refused("$.evidence", cases.NoValue)},
		{"evidence with a space", edit(fullCaseJSON, `"sealed:e2"`, `"sealed e2"`),
			refused("$.evidence[1]", cases.BadRef)},
		{"evidence over 128 bytes", edit(fullCaseJSON, `"sealed:e2"`, `"`+strings.Repeat("e", 129)+`"`),
			refused("$.evidence[1]", cases.BadRef)},
		{"due times with neither clock", edit(fullCaseJSON, `{"acknowledge":1800086400,"resolve":1800129600}`,
			`{}`), refused("$.due", cases.NoValue)},
		{"a due time before the case opened", edit(fullCaseJSON, `1800086400`, `1799999999`),
			refused("$.due.acknowledge", cases.BadDue)},
		{"a due time when the case opened", edit(fullCaseJSON, `1800129600`, `1800000000`),
			refused("$.due.resolve", cases.BadDue)},
		{"a due time out of range", edit(fullCaseJSON, `1800129600`, `9007199254740992`),
			refused("$.due.resolve", cases.BadTime)},
		{"no trail", edit(minimalCase, `,"trail":[{"state":"received","at":1800000000}]`, ``),
			refused("$.trail", cases.NoValue)},
		{"an empty trail", edit(minimalCase, `[{"state":"received","at":1800000000}]`, `[]`),
			refused("$.trail", cases.NoValue)},
		{"a step with no state", edit(minimalCase, `"state":"received",`, ``),
			refused("$.trail[0].state", cases.NoValue)},
		{"a step with no time", edit(minimalCase, `,"at":1800000000`, ``), refused("$.trail[0].at", cases.NoValue)},
		{"a step to an unknown state", edit(fullCaseJSON, `"acknowledged"`, `"open"`),
			refused("$.trail[1].state", cases.BadState)},
		{"a step at a time before 1970", edit(minimalCase, `1800000000`, `-1`), refused("$.trail[0].at", cases.BadTime)},
		{"a step at a fraction of a second", edit(minimalCase, `1800000000`, `1800000000.5`),
			refused("$.trail[0].at", strict.BadNumber)},
		{"a trail that doesn't start received", edit(minimalCase, `"received"`, `"acknowledged"`),
			refused("$.trail[0].state", cases.NotAMove)},
		{"a step earlier than the one before", edit(fullCaseJSON, `1800000060`, `1799999999`),
			refused("$.trail[1].at", cases.EarlierStep)},
		{"two refusals, each at its path", edit(edit(minimalCase, `"g-1"`, `""`), `"grievance"`, `"x"`),
			strict.Errors{{Path: "$.id", Problem: cases.BadIdentifier}, {Path: "$.kind", Problem: cases.BadKind}}},
		{"data after the case", minimalCase + ` {}`, refused("$", strict.TrailingData)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseCase", []byte(test.raw))
			got, err := cases.ParseCase([]byte(test.raw))
			if test.want == nil {
				if err != nil {
					t.Fatalf("ParseCase: %v", err)
				}
				return
			}
			var refusals strict.Errors
			if !errors.As(err, &refusals) {
				t.Fatalf("ParseCase: %v (%#v), want %v", err, got, test.want)
			}
			if !reflect.DeepEqual(refusals, test.want) {
				t.Errorf("ParseCase:\n got %v\nwant %v", refusals, test.want)
			}
			if !reflect.DeepEqual(got, cases.Case{}) {
				t.Errorf("ParseCase gave %#v with its refusals, want no case", got)
			}
		})
	}
}

func TestACaseParseCaseRefusesIsNotWritten(t *testing.T) {
	noTrail := fullCase()
	noTrail.Trail = nil
	badRef := fullCase()
	badRef.Evidence = []cases.SealedRef{"a@example.com"}
	notUTF8 := fullCase()
	notUTF8.ID = "report-\xff"
	for name, c := range map[string]cases.Case{"no trail": noTrail, "a contact as evidence": badRef,
		"an ID that isn't UTF-8": notUTF8} {
		t.Run(name, func(t *testing.T) {
			if data, err := json.Marshal(c); err == nil {
				t.Errorf("Marshal wrote %s, want a refusal", data)
			}
		})
	}
}
