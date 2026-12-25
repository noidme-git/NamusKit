package casejournal_test

import (
	"reflect"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
)

// clocks are the clock classes of the queue's tests: fast, acknowledged within an hour and decided within two; late,
// acknowledged within 70 minutes; slow, within a day and a week; and resolve-only, decided within three hours, with no
// promise to acknowledge.
var clocks = cases.Table{
	"fast":         {AcknowledgeWithin: time.Hour, ResolveWithin: 2 * time.Hour},
	"late":         {AcknowledgeWithin: 70 * time.Minute},
	"slow":         {AcknowledgeWithin: 24 * time.Hour, ResolveWithin: 7 * 24 * time.Hour},
	"resolve-only": {ResolveWithin: 3 * time.Hour},
}

// queued is a case in the queue, as a test expects it: its raw ID, the promise that places it, and when that runs
// out, in minutes after start; the empty promise for none.
type queued struct {
	id      string
	promise cases.Promise
	due     int
}

// twelveCases writes, on the clocks above, a journal of twelve cases, opened from start, and moved eleven minutes
// after it. It leaves the store open.
//
//	report-1   slow, opened at 0, received: acknowledged by 1440
//	report-2   late, opened at 0, received: acknowledged by 70
//	report-3   fast, opened at 1, received: acknowledged by 61
//	report-4   fast, opened at 2, acknowledged: decided by 122
//	report-5   no class, opened at 3, received: no promise
//	report-6   fast, opened at 4, held: decided by 124, held or not
//	report-7   fast, opened at 5, decided: waits for nothing
//	report-8   fast, opened at 6, decided and appealed: no promise, the decision having kept it
//	report-9   resolve-only, opened at 7, received: decided by 187
//	report-10  fast, opened at 8, closed: waits for nothing
//	report-11  fast, opened at 10, received: acknowledged by 70
//	report-12  fast, opened at 10, received: acknowledged by 70
func twelveCases(t *testing.T, h *harness) *casejournal.Store {
	t.Helper()
	options := h.options()
	options.Table = clocks
	store, err := casejournal.Open(options)
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	opens := []struct {
		id, class string
		at        int
	}{
		{"report-1", "slow", 0}, {"report-2", "late", 0}, {"report-3", "fast", 1}, {"report-4", "fast", 2},
		{"report-5", "", 3}, {"report-6", "fast", 4}, {"report-7", "fast", 5}, {"report-8", "fast", 6},
		{"report-9", "resolve-only", 7}, {"report-10", "fast", 8}, {"report-11", "fast", 10},
		{"report-12", "fast", 10},
	}
	for _, open := range opens {
		h.clock.Advance(start.Add(time.Duration(open.at) * time.Minute).Sub(h.clock.Now()))
		c := report(open.id)
		c.Class = open.class
		openCase(t, store, c, "system:intake")
	}
	h.clock.Advance(time.Minute)
	moves := map[string][]cases.State{
		"report-4":  {cases.Acknowledged},
		"report-6":  {cases.Acknowledged, cases.Held},
		"report-7":  {cases.Acknowledged, cases.Decided},
		"report-8":  {cases.Acknowledged, cases.Decided, cases.Reviewing},
		"report-10": {cases.Acknowledged, cases.Decided, cases.Closed},
	}
	for id, states := range moves {
		for _, to := range states {
			apply(t, store, cases.TicketNumberOf(id), casejournal.Move(to), "staff:alice")
		}
	}
	return store
}

// queuedOf is what a test expects of the queue: each case's raw ID, the promise that places it, and its due time in
// minutes after start.
func queuedOf(t *testing.T, waiting []casejournal.Queued) []queued {
	t.Helper()
	var got []queued
	for _, w := range waiting {
		due := -1
		if !w.Due.IsZero() {
			due = int(w.Due.Sub(start) / time.Minute)
		}
		got = append(got, queued{w.Case.ID, w.Promise, due})
	}
	return got
}

// The queue's twelve cases in its order, as twelveCases writes them, each with the promise that places it and its due
// time in minutes after start, -1 for none: the soonest due first, of those due at one time the earliest opened, then
// by ticket number (report-12's R-AQPF-75F4-XC2Q before report-11's R-DBT5-N9D1-P4GP), and those with no promise
// running last, the earliest opened first.
var (
	report3  = queued{"report-3", cases.Acknowledgement, 61}
	report2  = queued{"report-2", cases.Acknowledgement, 70}
	report12 = queued{"report-12", cases.Acknowledgement, 70}
	report11 = queued{"report-11", cases.Acknowledgement, 70}
	report4  = queued{"report-4", cases.Resolution, 122}
	report6  = queued{"report-6", cases.Resolution, 124}
	report9  = queued{"report-9", cases.Resolution, 187}
	report1  = queued{"report-1", cases.Acknowledgement, 1440}
	report5  = queued{"report-5", "", -1}
	report8  = queued{"report-8", "", -1}
)

// everyWaitingCase is the whole queue of twelveCases, in its order.
var everyWaitingCase = []queued{report3, report2, report12, report11, report4, report6, report9, report1, report5,
	report8}

func TestQueueOrdersTheCasesAwaitingADecisionByDueTime(t *testing.T) {
	tests := []struct {
		name  string
		query casejournal.Query
		want  []queued
	}{
		{"every case awaiting a decision", casejournal.Query{}, everyWaitingCase},
		{"the held cases", casejournal.Query{State: cases.Held}, []queued{report6}},
		{"the received cases", casejournal.Query{State: cases.Received},
			[]queued{report3, report2, report12, report11, report9, report1, report5}},
		{"a class's cases", casejournal.Query{Class: "fast"}, []queued{report3, report12, report11, report4, report6,
			report8}},
		{"the decided cases, which await none", casejournal.Query{State: cases.Decided}, nil},
		{"the closed cases, which await none", casejournal.Query{State: cases.Closed}, nil},
	}
	h := newHarness(t)
	store := twelveCases(t, h)
	defer closeStore(t, store)
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := queuedOf(t, store.Queue(test.query)); !reflect.DeepEqual(got, test.want) {
				t.Errorf("Queue gave\n%v\nwant\n%v", got, test.want)
			}
		})
	}
}

func TestQueueGivesEachCaseAsTheStoreHoldsIt(t *testing.T) {
	h := newHarness(t)
	store := twelveCases(t, h)
	defer closeStore(t, store)
	for _, w := range store.Queue(casejournal.Query{}) {
		file, found := store.Get(w.Number)
		if !found || !reflect.DeepEqual(w.CaseFile, file) {
			t.Errorf("Queue gave %s as %+v, want %+v", w.Number, w.CaseFile, file)
		}
		w.Case.Trail[0].State = cases.Closed
		if file, _ := store.Get(w.Number); file.Case.Trail[0].State != cases.Received {
			t.Errorf("a change to what Queue gave reached the store's case %s", w.Number)
		}
	}
}

func TestQueueIsTheSameAfterTheJournalIsReplayed(t *testing.T) {
	tests := []struct {
		name   string
		replay func(t *testing.T, h *harness, store *casejournal.Store) *casejournal.Store
	}{
		{"reopened", func(t *testing.T, h *harness, store *casejournal.Store) *casejournal.Store {
			closeStore(t, store)
			return h.open()
		}},
		{"reopened on no clocks, which keeps the promises made", func(t *testing.T, h *harness,
			store *casejournal.Store) *casejournal.Store {
			closeStore(t, store)
			h.clock.Advance(48 * time.Hour)
			return h.open()
		}},
		{"compacted, then reopened", func(t *testing.T, h *harness, store *casejournal.Store) *casejournal.Store {
			compact(t, store)
			closeStore(t, store)
			return h.open()
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store := test.replay(t, h, twelveCases(t, h))
			defer closeStore(t, store)
			if got := queuedOf(t, store.Queue(casejournal.Query{})); !reflect.DeepEqual(got, everyWaitingCase) {
				t.Errorf("after the journal is replayed Queue gave\n%v\nwant\n%v", got, everyWaitingCase)
			}
		})
	}
}

func TestQueueGivesTheCasesOfTheStaffQueuesAsked(t *testing.T) {
	h := newHarness(t)
	store := twelveCases(t, h)
	defer closeStore(t, store)
	for _, id := range []string{"report-3", "report-6", "report-7"} {
		apply(t, store, cases.TicketNumberOf(id), casejournal.Refer(officers), "system:auto-hold")
	}
	general := []queued{report2, report12, report11, report4, report9, report1, report5, report8}
	tests := []struct {
		name  string
		query casejournal.Query
		want  []queued
		queue string // the staff queue each case given is in
	}{
		{"the officers' queue, which leaves out its decided case", casejournal.Query{Queues: []string{officers}},
			[]queued{report3, report6}, officers},
		{"the general queue", casejournal.Query{Queues: []string{""}}, general, ""},
		{"a queue no case is in", casejournal.Query{Queues: []string{"queue.night"}}, nil, ""},
		{"the held cases of the officers' queue", casejournal.Query{State: cases.Held, Queues: []string{officers}},
			[]queued{report6}, officers},
		{"the received cases of the general queue", casejournal.Query{State: cases.Received, Queues: []string{""}},
			[]queued{report2, report12, report11, report9, report1, report5}, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			waiting := store.Queue(test.query)
			if got := queuedOf(t, waiting); !reflect.DeepEqual(got, test.want) {
				t.Errorf("Queue gave\n%v\nwant\n%v", got, test.want)
			}
			for _, w := range waiting {
				if w.Queue != test.queue {
					t.Errorf("Queue gave %s in the staff queue %q, want %q", w.Case.ID, w.Queue, test.queue)
				}
			}
		})
	}
	everyQueue := []casejournal.Query{{}, {Queues: []string{}}, {Queues: []string{"", officers}},
		{Queues: []string{officers, ""}}}
	for _, query := range everyQueue {
		if got := queuedOf(t, store.Queue(query)); !reflect.DeepEqual(got, everyWaitingCase) {
			t.Errorf("Queue(%+v) gave\n%v\nwant every staff queue's cases\n%v", query, got, everyWaitingCase)
		}
	}
	if got := idsOf(store.Query(casejournal.Query{Queues: []string{officers}})); !slices.Equal(got,
		[]string{"report-3", "report-6", "report-7"}) {
		t.Errorf("Query gave the officers' queue as %v, want report-3, report-6 and report-7, decided", got)
	}
}
