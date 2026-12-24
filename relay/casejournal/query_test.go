package casejournal_test

import (
	"errors"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
)

// deviceE is a device's value, as package bans makes one: 64 lowercase hex digits.
var deviceE = strings.Repeat("e", 64)

// about is a report with id as its raw ID, about subject, on the clock class class.
func about(id string, subject cases.Subject, class string) cases.Case {
	c := report(id)
	c.Subject, c.Class = subject, class
	return c
}

// fourCases writes a journal of four cases, opened a minute apart: report-1 about the key keyA, on the class fast,
// decided; report-2 about an address of keyB's, on fast, held, and traced to the device deviceE and the blob blobC;
// report-3 about an event, received, and traced to the owner keyA and the device deviceE; and report-4 about the
// blob blobC, acknowledged. It leaves the store open.
func fourCases(t *testing.T, h *harness) *casejournal.Store {
	t.Helper()
	store := h.open()
	opens := []cases.Case{
		about("report-1", cases.Subject{Type: cases.SubjectKey, Value: keyA}, "fast"),
		about("report-2", cases.Subject{Type: cases.SubjectAddress, Value: "30402:" + keyB + ":listing-1"}, "fast"),
		about("report-3", cases.Subject{Type: cases.SubjectEvent, Value: idD}, ""),
		about("report-4", cases.Subject{Type: cases.SubjectBlob, Value: blobC}, ""),
	}
	for _, c := range opens {
		openCase(t, store, c, "system:intake")
		h.clock.Advance(time.Minute)
	}
	n := func(id string) cases.TicketNumber { return cases.TicketNumberOf(id) }
	apply(t, store, n("report-2"), casejournal.Trace(casejournal.Traces{Devices: []string{deviceE},
		Blobs: []string{blobC}}), "system:intake")
	apply(t, store, n("report-3"), casejournal.Trace(casejournal.Traces{Owners: []string{keyA},
		Devices: []string{deviceE}}), "staff:alice")
	moves := []struct {
		id string
		to cases.State
	}{
		{"report-1", cases.Acknowledged}, {"report-2", cases.Acknowledged}, {"report-4", cases.Acknowledged},
		{"report-1", cases.Decided}, {"report-2", cases.Held},
	}
	for _, move := range moves {
		h.clock.Advance(time.Minute)
		apply(t, store, n(move.id), casejournal.Move(move.to), "staff:alice")
	}
	return store
}

// idsOf is the raw IDs of files' cases, in order.
func idsOf(files []casejournal.CaseFile) []string {
	var ids []string
	for _, file := range files {
		ids = append(ids, file.Case.ID)
	}
	return ids
}

func TestQueryFindsTheCasesThatMatch(t *testing.T) {
	tests := []struct {
		name  string
		query casejournal.Query
		want  []string
	}{
		{"every case", casejournal.Query{}, []string{"report-1", "report-2", "report-3", "report-4"}},
		{"by state", casejournal.Query{State: cases.Held}, []string{"report-2"}},
		{"by another state", casejournal.Query{State: cases.Received}, []string{"report-3"}},
		{"by clock", casejournal.Query{Class: "fast"}, []string{"report-1", "report-2"}},
		{"by owner key, the subject's or traced", casejournal.Query{Owner: keyA}, []string{"report-1", "report-3"}},
		{"by owner key, an address's", casejournal.Query{Owner: keyB}, []string{"report-2"}},
		{"by device", casejournal.Query{Device: deviceE}, []string{"report-2", "report-3"}},
		{"by photo hash, the subject's or traced", casejournal.Query{Blob: blobC}, []string{"report-2", "report-4"}},
		{"by owner key and state", casejournal.Query{Owner: keyA, State: cases.Received}, []string{"report-3"}},
		{"by device and clock", casejournal.Query{Device: deviceE, Class: "fast"}, []string{"report-2"}},
		{"by an owner key no case has", casejournal.Query{Owner: idD}, nil},
		{"by a device no case has", casejournal.Query{Device: keyA}, nil},
	}
	h := newHarness(t)
	store := fourCases(t, h)
	phases := []struct {
		name string
		next func()
	}{
		{"as written", func() {}},
		{"reopened", func() {
			closeStore(t, store)
			store = h.open()
		}},
		{"compacted and reopened", func() {
			compact(t, store)
			closeStore(t, store)
			store = h.open()
		}},
	}
	for _, phase := range phases {
		phase.next()
		for _, test := range tests {
			if got := idsOf(store.Query(test.query)); !slices.Equal(got, test.want) {
				t.Errorf("%s, %s: Query gave %v, want %v", phase.name, test.name, got, test.want)
			}
		}
	}
	closeStore(t, store)
}

func TestTraceAddsOnlyWhatsNew(t *testing.T) {
	h := newHarness(t)
	store := h.open()
	defer store.Close()
	file := openCase(t, store, about("report-1", cases.Subject{Type: cases.SubjectKey, Value: keyA}, ""),
		"system:intake")
	if !slices.Equal(file.Traces.Owners, []string{keyA}) || file.Traces.Devices != nil || file.Traces.Blobs != nil {
		t.Fatalf("a case about a key has the traces %+v, want the key as its owner alone", file.Traces)
	}
	file = apply(t, store, file.Number, casejournal.Trace(casejournal.Traces{Owners: []string{keyB, keyA},
		Blobs: []string{blobC, blobC}}), "staff:alice")
	if !slices.Equal(file.Traces.Owners, []string{keyA, keyB}) || !slices.Equal(file.Traces.Blobs, []string{blobC}) {
		t.Errorf("after a trace, the case has %+v, want the owners keyA then keyB, and the blob blobC once",
			file.Traces)
	}
}

func TestTraceRefusesWhatIsntATrace(t *testing.T) {
	many := make([]string, 65)
	for index := range many {
		many[index] = strings.Repeat("0", 62) + string("0123456789abcdef"[index/16]) +
			string("0123456789abcdef"[index%16])
	}
	tests := []struct {
		name   string
		traces casejournal.Traces
	}{
		{"no value", casejournal.Traces{}},
		{"empty lists", casejournal.Traces{Owners: []string{}, Devices: []string{}}},
		{"a name for an owner", casejournal.Traces{Owners: []string{"jane@example.org"}}},
		{"a hash in capitals", casejournal.Traces{Blobs: []string{strings.ToUpper(blobC)}}},
		{"a hash cut short", casejournal.Traces{Devices: []string{deviceE[:63]}}},
		{"more than 64 of a kind", casejournal.Traces{Owners: many}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store := h.open()
			defer store.Close()
			file := openCase(t, store, report("report-1"), "system:intake")
			if _, err := store.Apply(file.Number, casejournal.Trace(test.traces), "staff:alice"); !errors.Is(err,
				casejournal.ErrTrace) {
				t.Errorf("Trace gave %v, want %v", err, casejournal.ErrTrace)
			}
			if got := verified(t, store); got.Lines != 1 {
				t.Errorf("a refused trace wrote %d lines, want none", got.Lines-1)
			}
		})
	}
}
