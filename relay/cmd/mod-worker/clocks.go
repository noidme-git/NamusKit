package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"os"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/webhook"
)

// The folder the worker keeps its record of the alerts it told in, inside its moderation module's data folder, the
// record's file, and how often it scans its cases' clocks.
const (
	clocksFolder = "clocks"
	toldFile     = "told.journal"
	// scanEvery is how long the worker waits between its scans of the clocks: a minute, so an alert comes within a
	// minute of its point.
	scanEvery = time.Minute
)

// alertsConfig is how the worker tells the operator's staff that a case's clock has come to a point (SR5), as its
// moderation profile gives it: who an alert goes to, by the rota, and where it's posted.
type alertsConfig struct {
	// Rota is the path of the operator's rota (cases.ParseRota): the shifts of its on-call, and a route for each level
	// of alert; beside the profile when it's relative.
	Rota string `json:"rota"`
	// Webhook is the webhook each scan's alerts are posted to, for a service the operator picks to pass on.
	Webhook webhookConfig `json:"webhook"`
}

// webhookConfig names the secrets of the webhook the alerts are posted to: its URL, which often holds the service's
// credential itself, and the Authorization header the service asks for, so neither is ever written in the profile.
type webhookConfig struct {
	// URL names the secret whose file holds the webhook's URL: https, or http to a loopback address.
	URL config.Secret `json:"url"`
	// Authorization names the secret whose file holds the Authorization header's value, one line; zero when the
	// service asks for none.
	Authorization config.Secret `json:"authorization"`
}

// notifier tells the operator's staff of the alerts a scan of the clocks raises, each with the recipients the rota
// routes it to: the worker's seam for an alert's channel, a webhook's adapter (webhookNotifier) or another, such as
// an email's. It returns once the channel has taken every alert, or an error, after which the scan tells them again.
type notifier interface {
	// Notify tells alerts, each to its recipients.
	Notify(ctx context.Context, alerts []routed) error
}

// routed is an alert and the recipients the rota routes it to: names the notifier's channel knows, never an address.
type routed struct {
	alert cases.Alert
	to    []string
}

// alertLine is an alert as the worker posts it and journals it: the case by its ticket number, the clock class, the
// promise and its due time, in seconds since 1970, the point on the clock, and the recipients.
type alertLine struct {
	Ticket  cases.TicketNumber `json:"ticket"`
	Class   string             `json:"class"`
	Promise cases.Promise      `json:"promise"`
	Due     int64              `json:"due"`
	Level   cases.Level        `json:"level"`
	To      []string           `json:"to"`
}

// lineOf is r as the worker posts it.
func lineOf(r routed) alertLine {
	to := r.to
	if to == nil {
		to = []string{}
	}
	return alertLine{Ticket: r.alert.Number, Class: r.alert.Class, Promise: r.alert.Promise, Due: r.alert.Due.Unix(),
		Level: r.alert.Level, To: to}
}

// levelWords say what level, a point on a clock, means, for a person to read.
func levelWords(level cases.Level) string {
	switch level {
	case cases.Warn:
		return "due soon"
	case cases.Page:
		return "due very soon"
	}
	return "missed"
}

// levelCount is the name of the counter of the alerts told at level.
func levelCount(level cases.Level) string {
	switch level {
	case cases.Warn:
		return "alerts.warn"
	case cases.Page:
		return "alerts.page"
	}
	return "alerts.missed"
}

// textOf is r as a line for a person to read, which a chat service's incoming webhook shows as it is, as in
// "R-7K2M-9QXD-4HTA (standard): the resolution is missed, due 2027-01-30T09:30:00Z; for on-call-1, officer".
func textOf(r routed) string {
	return fmt.Sprintf("%s (%s): the %s is %s, due %s; for %s", r.alert.Number, r.alert.Class, r.alert.Promise,
		levelWords(r.alert.Level), r.alert.Due.UTC().Format(time.RFC3339), strings.Join(r.to, ", "))
}

// webhookNotifier posts each scan's alerts to a webhook, as one JSON object: "text", the alerts as lines for a
// person to read, which a chat service shows as it is; and "alerts", the alerts as values (alertLine), for a service
// that routes them to the recipients each names.
type webhookNotifier struct {
	hook *webhook.Webhook
}

// Notify posts alerts in one post.
func (n webhookNotifier) Notify(ctx context.Context, alerts []routed) error {
	post := struct {
		Text   string      `json:"text"`
		Alerts []alertLine `json:"alerts"`
	}{Alerts: make([]alertLine, 0, len(alerts))}
	texts := make([]string, 0, len(alerts))
	for _, alert := range alerts {
		post.Alerts = append(post.Alerts, lineOf(alert))
		texts = append(texts, textOf(alert))
	}
	post.Text = strings.Join(texts, "\n")
	body, err := json.Marshal(post)
	if err != nil {
		return err
	}
	return n.hook.Post(ctx, body)
}

// errCredential is a webhook's credential, or URL, that isn't one line of text.
var errCredential = errors.New("the alerts' webhook: a secret that isn't one line of text")

// notifierFor makes the notifier the profile's alerts name: their webhook, at the URL its secret's file holds, with
// the Authorization header the other's holds, when the profile names one. It refuses, naming neither, a secret the
// instance doesn't map or whose file keyfile refuses, one that isn't one line of text, and a URL the webhook doesn't
// post to (webhook.ErrURL).
func notifierFor(s setting) (notifier, error) {
	read := func(what string, secret config.Secret) (string, error) {
		key, err := keyfile.Load(s.scope, secret)
		if err != nil {
			return "", fmt.Errorf("the alerts' webhook's %s: %w", what, err)
		}
		raw := key.Bytes()
		defer clear(raw)
		text := strings.TrimSuffix(string(raw), "\n")
		if text == "" || strings.ContainsAny(text, "\r\n") {
			return "", errCredential
		}
		return text, nil
	}
	address, err := read("URL", s.profile.Alerts.Webhook.URL)
	if err != nil {
		return nil, err
	}
	var header http.Header
	if secret := s.profile.Alerts.Webhook.Authorization; secret != (config.Secret{}) {
		credential, err := read("credential", secret)
		if err != nil {
			return nil, err
		}
		header = http.Header{"Authorization": {credential}}
	}
	hook, err := webhook.New(address, webhook.Options{Header: header})
	if err != nil {
		return nil, fmt.Errorf("the alerts' webhook: %w", err)
	}
	return webhookNotifier{hook: hook}, nil
}

// readRota reads the operator's rota at path, its time zone from the system's zone database.
func readRota(path string) (cases.Rota, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return cases.Rota{}, err
	}
	rota, err := cases.ParseRota(data, time.LoadLocation)
	if err != nil {
		return cases.Rota{}, fmt.Errorf("%s: %w", path, err)
	}
	return rota, nil
}

// toldAlert is a line of the told journal: an alert the worker told, with when it told it.
type toldAlert struct {
	Ticket  cases.TicketNumber `json:"ticket"`
	Class   string             `json:"class"`
	Promise cases.Promise      `json:"promise"`
	Due     int64              `json:"due"`
	Level   cases.Level        `json:"level"`
	To      []string           `json:"to"`
	Told    int64              `json:"told"`
}

// keeper keeps the clocks of the operator's open cases (SR5): each scan raises an alert for each promise of a case
// awaiting a decision that has come to its point to warn, to page or its due time (cases.Scan), routes each by the
// rota, at the scan's time, to the recipients its level goes to, and tells them through the notifier. It journals
// each alert it told, a missed clock too, with when, in the told journal: so no point is told twice, after a restart
// too, and each miss is on record with when the staff were told. An alert the rota routes to no one is journaled
// told to no one, and counted. One goroutine scans at a time.
type keeper struct {
	cases    *casejournal.Store
	table    cases.Table // the clocks the cases opened on, by class
	rota     cases.Rota
	notifier notifier
	told     *journal.Journal[toldAlert]
	sent     []cases.Alert // the alerts told about the cases awaiting a decision, as cases.Scan takes them
	now      func() time.Time
	tally    tally
}

// openKeeper opens the told journal in folder, and reads back the alerts it holds, so a scan tells none of them again.
func openKeeper(k keeper, folder string, p parts) (*keeper, error) {
	told, err := journal.Open[toldAlert](journal.Options{Dir: folder, Name: toldFile, Random: p.random, Log: p.log})
	if err != nil {
		return nil, err
	}
	err = told.Replay(func(t toldAlert) error {
		k.sent = append(k.sent, cases.Alert{Number: t.Ticket, Class: t.Class, Promise: t.Promise,
			Due: time.Unix(t.Due, 0).UTC(), Level: t.Level})
		return nil
	})
	if err != nil {
		_ = told.Close()
		return nil, err
	}
	k.told = told
	return &k, nil
}

// scan scans the clocks of the cases awaiting a decision at the keeper's time, and tells each alert it raises, as
// keeper says: those the rota routes to someone in one notice, then each journaled; those it routes to no one
// journaled at once. It returns the notifier's error when the alerts weren't told, which a scan after tells again,
// and the journal's when an alert told couldn't be journaled, which a scan after tells again too.
func (k *keeper) scan(ctx context.Context) error {
	now := k.now()
	queued := k.cases.Queue(casejournal.Query{})
	open := make([]cases.Case, 0, len(queued))
	awaiting := map[cases.TicketNumber]bool{}
	for _, q := range queued {
		open = append(open, q.Case)
		awaiting[q.Number] = true
	}
	kept := k.sent[:0]
	for _, alert := range k.sent {
		if awaiting[alert.Number] {
			kept = append(kept, alert)
		}
	}
	k.sent = kept
	var tell, nowhere []routed
	for _, alert := range cases.Scan(now, open, k.table, k.sent) {
		if to := k.rota.Route(alert, now); len(to) > 0 {
			tell = append(tell, routed{alert: alert, to: to})
		} else {
			nowhere = append(nowhere, routed{alert: alert})
		}
	}
	if err := k.record(nowhere, now); err != nil {
		return err
	}
	k.tally.Add("alerts.unrouted", len(nowhere))
	if len(tell) == 0 {
		return nil
	}
	if err := k.notifier.Notify(ctx, tell); err != nil {
		k.tally.Add("alerts.failed", len(tell))
		return err
	}
	if err := k.record(tell, now); err != nil {
		return err
	}
	for _, r := range tell {
		k.tally.Add(levelCount(r.alert.Level), 1)
	}
	return nil
}

// record journals alerts, told at now, and keeps each as sent.
func (k *keeper) record(alerts []routed, now time.Time) error {
	for _, r := range alerts {
		line := lineOf(r)
		if err := k.told.Append(toldAlert{Ticket: line.Ticket, Class: line.Class, Promise: line.Promise,
			Due: line.Due, Level: line.Level, To: line.To, Told: now.Unix()}); err != nil {
			return err
		}
		k.sent = append(k.sent, r.alert)
	}
	return nil
}
