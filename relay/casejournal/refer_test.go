package casejournal_test

import (
	"errors"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
)

// officers is a staff queue, as an operator names one that only some of its staff see.
const officers = "queue.officer"

func TestReferPutsACaseInAStaffQueue(t *testing.T) {
	longest := strings.Repeat("q", 128)
	h := newHarness(t)
	store := h.open()
	defer closeStore(t, store)
	file := openCase(t, store, report("report-1"), "system:intake")
	if file.Queue != "" {
		t.Fatalf("a case opened in the staff queue %q, want the general queue", file.Queue)
	}
	steps := []struct {
		name  string
		queue string
		by    casejournal.Actor
		data  string // the line's data, as the journal holds it
	}{
		{"a module refers it to a queue only some staff see", officers, "system:auto-hold",
			`{"queue":"queue.officer"}`},
		{"a member of staff refers it to another", "queue:night_shift-2", "staff:7f3a",
			`{"queue":"queue:night_shift-2"}`},
		{"to one of the longest name", longest, "staff:7f3a", `{"queue":"` + longest + `"}`},
		{"and back to the general queue", "", "staff:7f3a", `{"queue":""}`},
	}
	for _, step := range steps {
		got := apply(t, store, file.Number, casejournal.Refer(step.queue), step.by)
		if got.Queue != step.queue {
			t.Errorf("%s: Apply gave the staff queue %q, want %q", step.name, got.Queue, step.queue)
		}
		if kept, _ := store.Get(file.Number); kept.Queue != step.queue || kept.Case.State() != cases.Received {
			t.Errorf("%s: the store holds the case in %q, %s; want %q, received", step.name, kept.Queue,
				kept.Case.State(), step.queue)
		}
		want := `"actor":"` + string(step.by) + `","op":"refer","case":"` + file.Number.String() + `","data":` +
			step.data + `,"hash"`
		lines := h.lines()
		if last := lines[len(lines)-1]; !strings.Contains(last, want) {
			t.Errorf("%s: the journal's last line is\n%s\nwant it to hold\n%s", step.name, last, want)
		}
	}
	if got := verified(t, store); got.Lines != 1+len(steps) {
		t.Errorf("the journal has %d lines, want %d", got.Lines, 1+len(steps))
	}
}

func TestAStaffQueueIsKeptWhenTheJournalIsReplayed(t *testing.T) {
	tests := []struct {
		name   string
		replay func(t *testing.T, h *harness, store *casejournal.Store) *casejournal.Store
	}{
		{"reopened", func(t *testing.T, h *harness, store *casejournal.Store) *casejournal.Store {
			closeStore(t, store)
			return h.open()
		}},
		{"compacted", func(t *testing.T, _ *harness, store *casejournal.Store) *casejournal.Store {
			compact(t, store)
			return store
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
			store := h.open()
			referred := openCase(t, store, report("report-1"), "system:intake").Number
			general := openCase(t, store, report("report-2"), "system:intake").Number
			returned := openCase(t, store, report("report-3"), "system:intake").Number
			apply(t, store, referred, casejournal.Refer(officers), "system:auto-hold")
			apply(t, store, returned, casejournal.Refer(officers), "system:auto-hold")
			apply(t, store, returned, casejournal.Refer(""), "staff:alice")
			store = test.replay(t, h, store)
			defer closeStore(t, store)
			for n, want := range map[cases.TicketNumber]string{referred: officers, general: "", returned: ""} {
				if file, _ := store.Get(n); file.Queue != want {
					t.Errorf("after the journal is replayed, case %s is in %q, want %q", n, file.Queue, want)
				}
			}
			if _, err := store.Apply(referred, casejournal.Refer(officers), "staff:alice"); !errors.Is(err,
				casejournal.ErrInQueue) {
				t.Errorf("after the journal is replayed, a referral to the queue the case is in gave %v, want %v",
					err, casejournal.ErrInQueue)
			}
		})
	}
}

func TestOpenRefusesAReferralTheStoreDoesntWrite(t *testing.T) {
	// The journal: line 2 opens a case, line 3 refers it to the officers' queue, line 4 back to the general queue,
	// and line 5 is Close's checkpoint. Compacted, line 3 is the case's snapshot, in the officers' queue.
	edit := func(line int, from, to string) func(lines []string) []string {
		return func(lines []string) []string {
			lines[line-1] = rehash(strings.Replace(lines[line-1], from, to, 1))
			return lines
		}
	}
	tests := []struct {
		name      string
		compacted bool
		edit      func(lines []string) []string
		line      int
	}{
		{"a referral to a name that isn't a staff queue, hashed again", false,
			edit(3, `"queue":"queue.officer"`, `"queue":"queue officer"`), 3},
		{"a referral that names no queue, hashed again", false,
			edit(3, `"data":{"queue":"queue.officer"}`, `"data":{}`), 3},
		{"a referral to no queue, as null, hashed again", false,
			edit(3, `"data":{"queue":"queue.officer"}`, `"data":{"queue":null}`), 3},
		{"a referral to the queue the case is in, hashed again", false,
			edit(4, `"data":{"queue":""}`, `"data":{"queue":"queue.officer"}`), 4},
		{"a snapshot in a name that isn't a staff queue, hashed again", true,
			edit(3, `"queue":"queue.officer"`, `"queue":"queue officer"`), 3},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store := h.open()
			n := openCase(t, store, report("report-1"), "system:intake").Number
			apply(t, store, n, casejournal.Refer(officers), "system:auto-hold")
			if test.compacted {
				compact(t, store)
			} else {
				apply(t, store, n, casejournal.Refer(""), "staff:alice")
			}
			closeStore(t, store)
			lines := h.lines()
			h.write(test.edit(slices.Clone(lines)))
			if changed := h.lines(); slices.Equal(changed, lines) {
				t.Fatal("the edit changed nothing")
			}
			store, err := casejournal.Open(h.options())
			if err == nil {
				store.Close()
				t.Fatal("Open took the line")
			}
			if found := breakOf(t, err); found.Line != test.line || !errors.Is(err, casejournal.ErrDamaged) {
				t.Errorf("Open found line %d: %v; want line %d: %v", found.Line, found.Problem, test.line,
					casejournal.ErrDamaged)
			}
			if strings.Contains(err.Error(), "queue") {
				t.Errorf("the error %q repeats what a line holds", err)
			}
		})
	}
}

func TestReferRefusesWhatIsntAStaffQueue(t *testing.T) {
	tests := []struct {
		name  string
		in    string // the staff queue the case is in before
		queue string
		want  error
	}{
		{"a name with a space", "", "queue officer", casejournal.ErrQueue},
		{"an address", "", "jane@example.org", casejournal.ErrQueue},
		{"a name not in ASCII", "", "queue.é", casejournal.ErrQueue},
		{"a name too long", "", strings.Repeat("q", 129), casejournal.ErrQueue},
		{"the general queue, which the case is in", "", "", casejournal.ErrInQueue},
		{"the staff queue the case is in", officers, officers, casejournal.ErrInQueue},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			h := newHarness(t)
			store := h.open()
			defer closeStore(t, store)
			file := openCase(t, store, report("report-1"), "system:intake")
			if test.in != "" {
				apply(t, store, file.Number, casejournal.Refer(test.in), "system:auto-hold")
			}
			before := verified(t, store).Lines
			if _, err := store.Apply(file.Number, casejournal.Refer(test.queue), "staff:alice"); !errors.Is(err,
				test.want) {
				t.Errorf("Refer(%q) gave %v, want %v", test.queue, err, test.want)
			}
			if got := verified(t, store).Lines; got != before {
				t.Errorf("a refused referral wrote %d lines, want none", got-before)
			}
			if kept, _ := store.Get(file.Number); kept.Queue != test.in {
				t.Errorf("after a refused referral the case is in %q, want %q", kept.Queue, test.in)
			}
		})
	}
}
