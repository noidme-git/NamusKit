package main

import (
	"context"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/spool"
	"github.com/noidme-git/NamusKit/relay/webhook"
)

// day is a day on the tests' clock.
const day = 24 * time.Hour

// postedAlert is one alert as a test's webhook service was posted it.
type postedAlert struct {
	Ticket  string   `json:"ticket"`
	Class   string   `json:"class"`
	Promise string   `json:"promise"`
	Due     int64    `json:"due"`
	Level   string   `json:"level"`
	To      []string `json:"to"`
}

// hookService is a test's webhook service on loopback, which the clocks' alerts are posted to: it keeps the alerts
// of each post, and answers with the status it's set to, 200 at first.
type hookService struct {
	server *httptest.Server
	status atomic.Int32
	lock   sync.Mutex
	posts  [][]postedAlert
	taken  chan struct{} // holds a token once a post was taken since waitForPost last looked
}

// newHookService starts a webhook service that answers 200, and stops it when the test ends.
func newHookService(t *testing.T) *hookService {
	t.Helper()
	h := &hookService{taken: make(chan struct{}, 1)}
	h.status.Store(http.StatusOK)
	h.server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		data, _ := io.ReadAll(r.Body)
		var post struct {
			Text   string        `json:"text"`
			Alerts []postedAlert `json:"alerts"`
		}
		if err := json.Unmarshal(data, &post); err != nil || post.Text == "" || r.Method != http.MethodPost ||
			r.Header.Get("Content-Type") != "application/json" {
			t.Errorf("the webhook was sent %s %q, which isn't a post of the alerts with their text", r.Method, data)
		}
		status := int(h.status.Load())
		if status == http.StatusOK {
			h.lock.Lock()
			h.posts = append(h.posts, post.Alerts)
			h.lock.Unlock()
			select {
			case h.taken <- struct{}{}:
			default:
			}
		}
		w.WriteHeader(status)
	}))
	t.Cleanup(h.server.Close)
	return h
}

// edit points the setting's alerts at the service.
func (h *hookService) edit() edit {
	return edit{alertWebhookSecret, []string{placeholderWebhook, h.server.URL + "/alerts"}}
}

// waitForPost waits until the service has taken a post since it was last asked, and fails t when it hasn't within
// ten seconds.
func (h *hookService) waitForPost(t *testing.T) {
	t.Helper()
	select {
	case <-h.taken:
	case <-time.After(10 * time.Second):
		t.Fatal("the webhook was posted no alert")
	}
}

// take gives the posts the service has taken since it was last asked, and forgets them.
func (h *hookService) take() [][]postedAlert {
	h.lock.Lock()
	defer h.lock.Unlock()
	posts := h.posts
	h.posts = nil
	return posts
}

// openDraftCase opens a case on the standard clock as one of the relay's services would, by a draft about the blob
// seed works out, and returns its ticket number: a draft's case is acknowledged as it opens, so only its resolution
// runs.
func (r *running) openDraftCase(t *testing.T, seed string) cases.TicketNumber {
	t.Helper()
	drafts, err := spool.Open(filepath.Join(r.dir, "drafts"))
	if err != nil {
		t.Fatal(err)
	}
	defer drafts.Close()
	name, err := drafts.Put(contract.TicketDraft{Subject: contract.Ref{Type: contract.RefBlob,
		Value: hex.EncodeToString(sum(seed))}, ReasonID: "blob.report", Class: standard, Source: "blob.server",
		At: r.clock.Now()})
	if err != nil {
		t.Fatal(err)
	}
	if err := r.opened.worker.takeDrafts(context.Background()); err != nil {
		t.Fatalf("takeDrafts: %v", err)
	}
	return cases.TicketNumberOf(cases.DraftIDPrefix + name)
}

// at moves the worker's clock on to after since the start.
func (r *running) at(after time.Duration) {
	r.clock.Advance(start.Add(after).Sub(r.clock.Now()))
}

// warnAndPage is the edit that gives the standard clock's resolution a point to warn, two days before it's due, and
// one to page, a day before; it promises no acknowledgement, whose day would come before either point.
var warnAndPage = edit{"moderation.json", []string{`{"acknowledgeWithin": "1d", "resolveWithin": "15d"}`,
	`{"resolveWithin": "15d", "warnBefore": "2d", "pageBefore": "1d"}`}}

// TestEachPointOfAClockIsToldOnceToWhomTheRotaRoutesIt: as a case's resolution comes to its point to warn, to page,
// and its due time, each scan of the clocks posts the alert to the webhook once, with the recipients the rota routes
// its level to: the warning to the desk, the page to the on-call, and the miss to the on-call and the officer; a scan
// with no new point posts nothing. Each alert told is journaled, the miss too, so after a restart no point is told
// again.
func TestEachPointOfAClockIsToldOnceToWhomTheRotaRoutesIt(t *testing.T) {
	h := newHookService(t)
	r := openTestWorker(t, h.edit(), warnAndPage)
	number := r.openDraftCase(t, "photo")
	due := start.Add(15 * day).Unix()
	ctx := context.Background()
	for _, step := range []struct {
		after time.Duration
		level string
		to    []string
	}{
		{0, "", nil},
		{13 * day, "warn", []string{"desk"}},
		{13*day + time.Hour, "", nil},
		{14 * day, "page", []string{"on-call-1"}},
		{15 * day, "missed", []string{"on-call-1", "officer"}},
		{16 * day, "", nil},
	} {
		r.at(step.after)
		if err := r.opened.clocks.scan(ctx); err != nil {
			t.Fatalf("after %s, scan: %v", step.after, err)
		}
		checkPosts(t, step.after, h.take(), number, due, step.level, step.to)
	}
	if err := r.reopen(t); err != nil {
		t.Fatalf("reopen: %v", err)
	}
	if err := r.opened.clocks.scan(ctx); err != nil {
		t.Fatalf("after the restart, scan: %v", err)
	}
	if posts := h.take(); len(posts) != 0 {
		t.Errorf("after the restart, %d posts; want none, as each point was told", len(posts))
	}
	told := toldLines(t, r.dir)
	if len(told) != 3 || told[2].Level != "missed" || told[2].Ticket != number.String() || told[2].Told != due ||
		!slices.Equal(told[2].To, []string{"on-call-1", "officer"}) {
		t.Errorf("the told journal holds %+v; want the warning, the page and last the miss, told when it was due",
			told)
	}
	if counts := [...]int{r.tally.of("alerts.warn"), r.tally.of("alerts.page"), r.tally.of("alerts.missed")}; counts !=
		[...]int{1, 1, 1} {
		t.Errorf("counted %v alerts warned, paged and missed; want one each", counts)
	}
}

// TestAnAlertTheWebhookDoesntTakeIsToldLater: a post the webhook answers outside 2xx fails the scan, which the
// worker's loop runs again after a wait, and journals nothing; once the webhook takes posts again, the next scan
// posts the alert, once.
func TestAnAlertTheWebhookDoesntTakeIsToldLater(t *testing.T) {
	h := newHookService(t)
	r := openTestWorker(t, h.edit())
	number := r.openDraftCase(t, "photo")
	ctx := context.Background()
	r.at(15 * day)
	h.status.Store(http.StatusServiceUnavailable)
	if err := r.opened.clocks.scan(ctx); !errors.Is(err, webhook.ErrStatus) {
		t.Fatalf("scan with the webhook refusing = %v, want webhook.ErrStatus", err)
	}
	if told := toldLines(t, r.dir); len(told) != 0 {
		t.Errorf("the told journal holds %d alerts after a refused post, want none", len(told))
	}
	h.status.Store(http.StatusOK)
	r.at(15*day + time.Minute)
	for range 2 {
		if err := r.opened.clocks.scan(ctx); err != nil {
			t.Fatalf("scan: %v", err)
		}
	}
	checkPosts(t, 15*day, h.take(), number, start.Add(15*day).Unix(), "missed", []string{"on-call-1", "officer"})
	if r.tally.of("alerts.failed") != 1 || r.tally.of("alerts.missed") != 1 {
		t.Errorf("counted %d alerts failed and %d missed, want one each", r.tally.of("alerts.failed"),
			r.tally.of("alerts.missed"))
	}
}

// TestAnAlertTheRotaRoutesNowhereIsJournaledUntold: an alert of a level the rota gives no route for is posted to no
// one, but journaled, and counted unrouted, so it isn't raised again; the levels the rota routes are told still.
func TestAnAlertTheRotaRoutesNowhereIsJournaledUntold(t *testing.T) {
	h := newHookService(t)
	r := openTestWorker(t, h.edit(), warnAndPage, edit{"rota.json", []string{`"warn": {"to": ["desk"]}, `, ``}})
	number := r.openDraftCase(t, "photo")
	ctx := context.Background()
	for _, after := range []time.Duration{13 * day, 13*day + time.Hour} {
		r.at(after)
		if err := r.opened.clocks.scan(ctx); err != nil {
			t.Fatalf("after %s, scan: %v", after, err)
		}
		if posts := h.take(); len(posts) != 0 {
			t.Errorf("after %s, %d posts of a warning the rota routes nowhere; want none", after, len(posts))
		}
	}
	r.at(14 * day)
	if err := r.opened.clocks.scan(ctx); err != nil {
		t.Fatalf("scan: %v", err)
	}
	checkPosts(t, 14*day, h.take(), number, start.Add(15*day).Unix(), "page", []string{"on-call-1"})
	if told := toldLines(t, r.dir); len(told) != 2 || told[0].Level != "warn" || len(told[0].To) != 0 {
		t.Errorf("the told journal holds %+v; want the warning told to no one, then the page", told)
	}
	if r.tally.of("alerts.unrouted") != 1 {
		t.Errorf("counted %d alerts unrouted, want 1", r.tally.of("alerts.unrouted"))
	}
}

// TestTheOnCallIsWhoeversShiftItIs: the rota routes a page to whoever is on call at the time the scan tells it: a
// case missed in the day goes to the day's on-call, and one missed at night to the night's.
func TestTheOnCallIsWhoeversShiftItIs(t *testing.T) {
	h := newHookService(t)
	r := openTestWorker(t, h.edit(), edit{"rota.json", []string{
		`"shifts": [{"starts": "00:00", "ends": "00:00", "onCall": ["on-call-1"]}]`,
		`"shifts": [{"starts": "08:00", "ends": "20:00", "onCall": ["day-desk"]},
			{"starts": "20:00", "ends": "08:00", "onCall": ["night-desk"]}]`}})
	inTheDay := r.openDraftCase(t, "photo")
	r.at(12 * time.Hour)
	atNight := r.openDraftCase(t, "another photo")
	ctx := context.Background()
	for _, step := range []struct {
		after  time.Duration
		number cases.TicketNumber
		to     []string
	}{
		{15 * day, inTheDay, []string{"day-desk", "officer"}},
		{15*day + 12*time.Hour, atNight, []string{"night-desk", "officer"}},
	} {
		r.at(step.after)
		if err := r.opened.clocks.scan(ctx); err != nil {
			t.Fatalf("after %s, scan: %v", step.after, err)
		}
		checkPosts(t, step.after, h.take(), step.number, start.Add(step.after).Unix(), "missed", step.to)
	}
}

// checkPosts fails t unless posts is one post of one alert of the case numbered number's resolution, due at due, at
// level, to to; or no post at all, for an empty level.
func checkPosts(t *testing.T, after time.Duration, posts [][]postedAlert, number cases.TicketNumber, due int64,
	level string, to []string) {
	t.Helper()
	if level == "" {
		if len(posts) != 0 {
			t.Errorf("after %s, %d posts, want none", after, len(posts))
		}
		return
	}
	want := postedAlert{Ticket: number.String(), Class: standard, Promise: string(cases.Resolution), Due: due,
		Level: level, To: to}
	if len(posts) != 1 || len(posts[0]) != 1 || posts[0][0].Ticket != want.Ticket || posts[0][0].Class != want.Class ||
		posts[0][0].Promise != want.Promise || posts[0][0].Due != want.Due || posts[0][0].Level != want.Level ||
		!slices.Equal(posts[0][0].To, want.To) {
		t.Errorf("after %s, posted %+v; want one post of %+v", after, posts, want)
	}
}

// toldRecord is a line of the told journal, as an operator reads it.
type toldRecord struct {
	postedAlert
	Told int64 `json:"told"`
}

// toldLines reads the told journal the worker keeps in dir's data folder: each line after its header.
func toldLines(t *testing.T, dir string) []toldRecord {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(dir, "data", clocksFolder, toldFile))
	if err != nil {
		t.Fatal(err)
	}
	lines := strings.Split(strings.TrimSpace(string(data)), "\n")[1:]
	told := make([]toldRecord, 0, len(lines))
	for _, line := range lines {
		var record toldRecord
		if err := json.Unmarshal([]byte(line), &record); err != nil {
			t.Fatalf("the told journal holds a line that isn't an alert told: %v", err)
		}
		told = append(told, record)
	}
	return told
}
