package plans_test

import (
	"context"
	"encoding/json"
	"errors"
	"reflect"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// vanishedAt is when the vanishing key asks to vanish, in seconds since 1970.
const vanishedAt = 1_764_547_200

// thisRelay is the link the instance's relay answers at.
const thisRelay = "wss://relay.example.org"

// vanishInstance is fullInstance, answering at thisRelay.
func vanishInstance() plans.Instance {
	in := fullInstance()
	in.Relays = []string{thisRelay}
	return in
}

// vanishRequest is a request to vanish (NIP-62) the vanishing key signed, naming the relays given.
func vanishRequest(t *testing.T, relays ...string) nostr.Event {
	t.Helper()
	tags := [][]string{}
	for _, relay := range relays {
		tags = append(tags, []string{"relay", relay})
	}
	request, err := nostrtest.NewSigner("vanishing").Sign(context.Background(),
		nostr.Event{CreatedAt: vanishedAt, Kind: 62, Tags: tags, Content: "leaving"})
	if err != nil {
		t.Fatal(err)
	}
	return request
}

// rightsCase is the data-rights case a request to vanish opened.
func rightsCase(key string) cases.Case {
	return cases.Case{ID: "vanish-1", Kind: cases.Rights, Subject: cases.Subject{Type: cases.SubjectKey, Value: key},
		Reason: "rights.vanish", Trail: []cases.Step{{State: cases.Received, At: time.Unix(vanishedAt+60, 0).UTC()}}}
}

// vanishPlanJSON is the plan, on an instance that runs every module, of the vanishing that rightsCase opened for key,
// asked at seconds since 1970 and keeping nothing: the vanished ban first, dated a second after the request; then the
// key's events and the gift wraps to it, and its blobs, up to the request; the policy's memory of the key, its place
// in search and the push relay's passes bound to it; and the case decided.
func vanishPlanJSON(key string, at int64) string {
	until := strconv.FormatInt(at, 10)
	return planJSON(cases.TicketNumberOf("vanish-1").String(), "rights.vanish",
		`{"kind":"deny","bans":[{"type":"vanished","value":"`+key+`","at":`+strconv.FormatInt(at+1, 10)+`}]}`,
		`{"kind":"delete-events","keys":`+list(key)+`,"wrapsTo":`+list(key)+`,"until":`+until+`}`,
		`{"kind":"delete-blobs","keys":`+list(key)+`,"until":`+until+`}`,
		`{"kind":"forget","module":"policy","keys":`+list(key)+`}`,
		`{"kind":"evict","keys":`+list(key)+`}`,
		`{"kind":"forget","module":"push","keys":`+list(key)+`}`,
		moveDecided)
}

func TestVanishPlan(t *testing.T) {
	request := vanishRequest(t, thisRelay)
	key := request.PubKey
	plan, err := plans.Vanish{Case: rightsCase(key), Request: request}.Plan(vanishInstance())
	if err != nil {
		t.Fatalf("Plan: %v", err)
	}
	want := vanishPlanJSON(key, vanishedAt)
	written, err := json.Marshal(plan)
	if err != nil || string(written) != want {
		t.Errorf("Plan:\n got %s, %v\nwant %s", written, err, want)
	}
}

func TestVanishKeepsAllThatOpenCasesAndOrdersHold(t *testing.T) {
	request := vanishRequest(t, "ALL_RELAYS")
	key := request.PubKey
	address := "30402:" + key + ":desk-2"
	ticket := func(id string) string { return cases.TicketNumberOf(id).String() }
	report := plans.KeptCase{Case: cases.Case{ID: "report-9", Kind: cases.Report, Reason: "fraud",
		Subject: cases.Subject{Type: cases.SubjectAddress, Value: address}}, Blobs: []string{sampleBlob}}
	reportSeal := plans.Step{Kind: plans.KindSeal, Ticket: ticket("report-9"), Addresses: []string{address},
		Blobs: []string{sampleBlob}}
	order := plans.KeptCase{Case: cases.Case{ID: "order-3", Kind: cases.Order,
		Subject: cases.Subject{Type: cases.SubjectKey, Value: key}}, Held: []string{heldPostID},
		Blobs: []string{sampleBlob, otherBlob}}
	orderSeal := plans.Step{Kind: plans.KindSeal, Ticket: ticket("order-3"), Events: []string{heldPostID},
		Keys: []string{key}, WrapsTo: []string{key}, Blobs: []string{sampleBlob, otherBlob}}
	tests := []struct {
		name string
		keep []plans.KeptCase
		want []plans.Step
	}{
		{"a report about the key's address: its versions, and the photos they name", []plans.KeptCase{report},
			[]plans.Step{reportSeal}},
		{"an order about the key: its events, the gift wraps to it, its held events and every blob it owns",
			[]plans.KeptCase{order}, []plans.Step{orderSeal}},
		{"a report about one of the key's events, held: the event once, and its photos",
			[]plans.KeptCase{{Case: cases.Case{ID: "report-4", Kind: cases.Report, Reason: "fraud",
				Subject: cases.Subject{Type: cases.SubjectEvent, Value: sampleEventID}},
				Held: []string{sampleEventID}, Blobs: []string{sampleBlob}}},
			[]plans.Step{{Kind: plans.KindSeal, Ticket: ticket("report-4"), Events: []string{sampleEventID},
				Blobs: []string{sampleBlob}}}},
		{"a report about a blob of the key's, held: the blob once, and the post its hold holds",
			[]plans.KeptCase{{Case: cases.Case{ID: "report-5", Kind: cases.Report, Reason: "fraud",
				Subject: cases.Subject{Type: cases.SubjectBlob, Value: sampleBlob}},
				Held: []string{heldPostID}, Blobs: []string{sampleBlob}}},
			[]plans.Step{{Kind: plans.KindSeal, Ticket: ticket("report-5"), Events: []string{heldPostID},
				Blobs: []string{sampleBlob}}}},
		{"a report and an order, each sealed for its own case", []plans.KeptCase{report, order},
			[]plans.Step{reportSeal, orderSeal}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			plan, err := plans.Vanish{Case: rightsCase(key), Request: request, Keep: test.keep}.Plan(vanishInstance())
			if err != nil {
				t.Fatalf("Plan: %v", err)
			}
			if len(plan.Steps) < 2+len(test.want) || plan.Steps[0].Kind != plans.KindDeny {
				t.Fatalf("Plan = %+v; want the vanished ban first", plan.Steps)
			}
			if got := plan.Steps[1 : 1+len(test.want)]; !reflect.DeepEqual(got, test.want) {
				t.Errorf("seals = %+v\nwant    %+v", got, test.want)
			}
			if next := plan.Steps[1+len(test.want)]; next.Kind != plans.KindDeleteEvents {
				t.Errorf("step %d = %+v; want the deletions to start once what each case holds is sealed",
					1+len(test.want), next)
			}
		})
	}
}

func TestVanishHonoursOnlyARequestForThisRelay(t *testing.T) {
	tests := []struct {
		name   string
		relays []string
		honour bool
	}{
		{"this relay", []string{thisRelay}, true},
		{"every relay", []string{"ALL_RELAYS"}, true},
		{"this relay among others", []string{"wss://other.example.net", thisRelay}, true},
		{"this relay, written another way", []string{"WSS://Relay.Example.ORG:443/"}, true},
		{"another relay", []string{"wss://other.example.net"}, false},
		{"this relay's host on another port", []string{"wss://relay.example.org:7777"}, false},
		{"this relay's host on another path", []string{"wss://relay.example.org/other"}, false},
		{"every relay, in other letters", []string{"all_relays"}, false},
		{"no relay", nil, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			request := vanishRequest(t, test.relays...)
			_, err := plans.Vanish{Case: rightsCase(request.PubKey), Request: request}.Plan(vanishInstance())
			if test.honour && err != nil || !test.honour && !errors.Is(err, plans.ErrNotThisRelay) {
				t.Errorf("Plan: %v; honoured %v", err, test.honour)
			}
		})
	}
}

func TestVanishRefusesARequestDatedOutsideAPlansTimes(t *testing.T) {
	tests := []struct {
		name      string
		createdAt int64
		want      error
	}{
		{"as 1970 began, before a plan's first second", 0, plans.ErrDate},
		{"at a plan's first second", 1, nil},
		{"a second before a plan's last, its ban dated at the last", 1<<53 - 2, nil},
		{"at a plan's last second, its ban a second after it", 1<<53 - 1, plans.ErrDate},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			request, err := nostrtest.NewSigner("vanishing").Sign(context.Background(),
				nostr.Event{CreatedAt: test.createdAt, Kind: 62, Tags: [][]string{{"relay", thisRelay}}})
			if err != nil {
				t.Fatal(err)
			}
			plan, err := plans.Vanish{Case: rightsCase(request.PubKey), Request: request}.Plan(vanishInstance())
			if !errors.Is(err, test.want) {
				t.Errorf("Plan = %+v, %v; want %v", plan, err, test.want)
			}
		})
	}
}

func TestVanishRefusals(t *testing.T) {
	request := vanishRequest(t, thisRelay)
	key := request.PubKey
	tampered := request
	tampered.Content = "staying"
	note, err := nostrtest.NewSigner("vanishing").Sign(context.Background(),
		nostr.Event{CreatedAt: vanishedAt, Kind: 1, Tags: [][]string{{"relay", thisRelay}}})
	if err != nil {
		t.Fatal(err)
	}
	someoneElse := nostrtest.NewSigner("someone else").PublicKey()
	tests := []struct {
		name     string
		vanish   plans.Vanish
		instance plans.Instance
		want     error
	}{
		{"an event that isn't a request to vanish", plans.Vanish{Case: rightsCase(key), Request: note},
			vanishInstance(), plans.ErrNotVanish},
		{"a request its key didn't sign", plans.Vanish{Case: rightsCase(key), Request: tampered},
			vanishInstance(), plans.ErrUnsigned},
		{"a case about another key", plans.Vanish{Case: rightsCase(someoneElse), Request: request},
			vanishInstance(), plans.ErrSubject},
		{"a case with no ID", plans.Vanish{Case: cases.Case{Reason: "rights.vanish"}, Request: request},
			vanishInstance(), plans.ErrNoID},
		{"a kept case about another key's address", plans.Vanish{Case: rightsCase(key), Request: request,
			Keep: []plans.KeptCase{{Case: cases.Case{ID: "r", Subject: cases.Subject{Type: cases.SubjectAddress,
				Value: "30402:" + someoneElse + ":x"}}}}}, vanishInstance(), plans.ErrKeep},
		{"a kept case about another key", plans.Vanish{Case: rightsCase(key), Request: request,
			Keep: []plans.KeptCase{{Case: cases.Case{ID: "r", Subject: cases.Subject{Type: cases.SubjectKey,
				Value: someoneElse}}}}}, vanishInstance(), plans.ErrKeep},
		{"a kept case about nothing", plans.Vanish{Case: rightsCase(key), Request: request,
			Keep: []plans.KeptCase{{Case: cases.Case{ID: "r"}}}}, vanishInstance(), plans.ErrKeep},
		{"a kept case with no ID", plans.Vanish{Case: rightsCase(key), Request: request,
			Keep: []plans.KeptCase{{Case: cases.Case{Subject: cases.Subject{Type: cases.SubjectKey, Value: key}}}}},
			vanishInstance(), plans.ErrKeep},
		{"the vanishing's own case, kept", plans.Vanish{Case: rightsCase(key), Request: request,
			Keep: []plans.KeptCase{{Case: rightsCase(key)}}}, vanishInstance(), plans.ErrKeep},
		{"a kept case's held event that isn't an ID", plans.Vanish{Case: rightsCase(key), Request: request,
			Keep: []plans.KeptCase{{Case: cases.Case{ID: "r", Subject: cases.Subject{Type: cases.SubjectKey,
				Value: key}}, Held: []string{"x"}}}}, vanishInstance(), plans.ErrValue},
		{"a kept case's blob that isn't a hash", plans.Vanish{Case: rightsCase(key), Request: request,
			Keep: []plans.KeptCase{{Case: cases.Case{ID: "r", Subject: cases.Subject{Type: cases.SubjectKey,
				Value: key}}, Blobs: []string{"photo.jpg"}}}}, vanishInstance(), plans.ErrValue},
		{"a relay's link that isn't one", plans.Vanish{Case: rightsCase(key), Request: request},
			plans.Instance{Relays: []string{"https://relay.example.org"}}, plans.ErrRelay},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			plan, err := test.vanish.Plan(test.instance)
			if !errors.Is(err, test.want) {
				t.Errorf("Plan = %+v, %v; want %v", plan, err, test.want)
			}
		})
	}
}
