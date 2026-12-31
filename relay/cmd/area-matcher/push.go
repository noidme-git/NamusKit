package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"sync"

	"github.com/noidme-git/NamusKit/relay/push"
	"github.com/noidme-git/NamusKit/relay/pushclient"
	"github.com/noidme-git/NamusKit/relay/watch"
	"github.com/noidme-git/NamusKit/relay/watchstore"
)

// pushOp is the operation of a request that pushes a template to a pass, at the push relay.
const pushOp = "push"

// What the push relay answers a push with, as its answer's "result".
const (
	resultTaken = "taken" // it took the push, for the pass's device
	resultGone  = "gone"  // it serves the pass no longer
	resultWait  = "wait"  // the pass was pushed to too often, so it waits
)

// pushQueueAlerts is the most alerts that wait for a pusher; pushers is how many push at once.
const (
	pushQueueAlerts = 1024
	pushers         = 4
)

// The outcomes of the alerts, which the queue and the pushers count.
const (
	countAlertsDropped = "alerts.dropped"
	countAlertsEnded   = "alerts.ended"
	countTaken         = "pushes.taken"
	countGone          = "pushes.gone"
	countWait          = "pushes.wait"
	countOtherAnswer   = "pushes.other"
	countRefused       = "pushes.refused"
	countUnanswered    = "pushes.unanswered"
	countFailed        = "pushes.failed"
)

// pushCountNames are the names of the outcomes the queue and the pushers count.
func pushCountNames() []string {
	return []string{countAlertsDropped, countAlertsEnded, countTaken, countGone, countWait, countOtherAnswer,
		countRefused, countUnanswered, countFailed}
}

// alert is one alert a watch's throttle gives: the watch it's for, and how many new listings it counts.
type alert struct {
	key   watch.Key
	count int
}

// pusher sends each alert to the push relay the profile names when it goes, as the template the profile names, to
// the pass its watch holds then: an alert of a watch put again with another pass goes there, and one of a watch
// deleted or ended sends nothing. A request names the watch by its alert ID (watch.AlertID), never by its ID, and
// carries nothing of the listings but their count. Several goroutines may push through it at once.
type pusher struct {
	store   *watchstore.Store
	profile func() profile
	options pushclient.Options // what each client takes beside the push relay's URL, key and labels
	count   func(name string, n int)

	lock   sync.Mutex
	client *pushclient.Client // the client of relay, made again when the profile names another push relay
	relay  pushTarget
}

// newPusher makes a pusher of the watches store keeps, to the push relay profile names when each alert goes, through
// clients made with options, as the push relay's URL, key and labels; it counts how each alert ends with count.
func newPusher(store *watchstore.Store, profile func() profile, options pushclient.Options,
	count func(name string, n int)) *pusher {
	return &pusher{store: store, profile: profile, options: options, count: count}
}

// push sends a, and counts how it ended: as the push relay answered, or as the request failed. The push client tries
// again a request that has no answer; a push that ends otherwise isn't sent again, as the next alert of the watch
// counts what's new by then.
func (p *pusher) push(ctx context.Context, a alert) {
	w, _, found := p.store.Get(a.key)
	if !found {
		p.count(countAlertsEnded, 1)
		return
	}
	target := p.profile().push
	client, err := p.clientOf(target)
	if err != nil {
		p.count(countFailed, 1)
		return
	}
	answer, err := client.Send(ctx, pushOp, target.template.request(a, w.Pass))
	p.count(pushOutcome(answer, err), 1)
}

// clientOf returns the client of the push relay target names, made when the profile first names it.
func (p *pusher) clientOf(target pushTarget) (*pushclient.Client, error) {
	p.lock.Lock()
	defer p.lock.Unlock()
	if p.client != nil && p.relay.isRelay(target) {
		return p.client, nil
	}
	options := p.options
	options.URL, options.Key, options.Labels = target.url, target.key, target.labels
	client, err := pushclient.New(options)
	if err != nil {
		return nil, err
	}
	p.client, p.relay = client, target
	return client, nil
}

// isRelay reports whether t and other name the same push relay: its URL, its key and its labels.
func (t pushTarget) isRelay(other pushTarget) bool {
	return t.url == other.url && t.key == other.key && bytes.Equal(t.labels.Request, other.labels.Request) &&
		bytes.Equal(t.labels.Answer, other.labels.Answer)
}

// request is the fields of the request that pushes the template to pass for a: the pass, in base64url without
// padding; the template's name; its values, the watch's alert ID and the count; and, when the template takes the
// collapse ID a request asks for, its prefix and the alert ID, so a newer alert of the watch replaces the older.
func (t alertTemplate) request(a alert, pass []byte) map[string]any {
	id := watch.AlertID(a.key.ID)
	fields := map[string]any{
		"to":     map[string]any{"pass": base64.RawURLEncoding.EncodeToString(pass)},
		"t":      t.name,
		"values": map[string]any{t.idKey: id, t.countKey: a.count},
	}
	if t.collapse.Rule == push.RuleAsked {
		fields["cid"] = t.collapse.Prefix + id
	}
	return fields
}

// pushOutcome names how a push ended, from the push relay's answer or the error that ended the request.
func pushOutcome(answer []byte, err error) string {
	switch {
	case errors.Is(err, pushclient.ErrRefused):
		return countRefused
	case errors.Is(err, pushclient.ErrNoAnswer):
		return countUnanswered
	case err != nil:
		return countFailed
	}
	var read struct {
		Result string `json:"result"`
	}
	if json.Unmarshal(answer, &read) != nil {
		return countOtherAnswer
	}
	switch read.Result {
	case resultTaken:
		return countTaken
	case resultGone:
		return countGone
	case resultWait:
		return countWait
	}
	return countOtherAnswer
}

// pushQueue holds the alerts that wait for a pusher, at most its capacity. An alert that finds it full, as while the
// push relay is slow to answer, is dropped and counted, so no throttle and no listing waits on the push relay.
type pushQueue struct {
	alerts chan alert
	count  func(name string, n int)
}

// newPushQueue makes a queue of capacity alerts, which counts each alert it drops with count.
func newPushQueue(capacity int, count func(name string, n int)) pushQueue {
	return pushQueue{alerts: make(chan alert, capacity), count: count}
}

// send queues a without waiting, or drops it when the queue is full.
func (q pushQueue) send(a alert) {
	select {
	case q.alerts <- a:
	default:
		q.count(countAlertsDropped, 1)
	}
}

// drain pushes each alert queued, in turn, through p, until ctx ends.
func (q pushQueue) drain(ctx context.Context, p *pusher) {
	for {
		select {
		case <-ctx.Done():
			return
		case a := <-q.alerts:
			p.push(ctx, a)
		}
	}
}
