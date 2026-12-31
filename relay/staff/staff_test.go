package staff_test

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/staff"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// member is who the tests' sessions are for, as the operator's stores name a member of staff.
const member = "staff:7f3a"

// memberSeed works out the key that signs the member's requests, as nostrtest works keys out.
const memberSeed = "member"

// now is the worker's time in the tests.
func now() time.Time {
	return time.Unix(1800000000, 0)
}

// session is the member the tests' sessions are for, with their key.
func session() staff.Member {
	return staff.Member{By: member, Key: nostrtest.NewSigner(memberSeed).PublicKey()}
}

// signedBy is request, one line of JSON, as a request's line gives it: the content of an event of the staff channel's
// kind, made at made, signed by the key seed works out.
func signedBy(t *testing.T, seed string, made time.Time, request string) string {
	t.Helper()
	event, err := nostrtest.NewSigner(seed).Sign(t.Context(), nostr.Event{CreatedAt: made.Unix(),
		Kind: staff.RequestKind, Content: request})
	if err != nil {
		t.Fatal(err)
	}
	raw, err := json.Marshal(event)
	if err != nil {
		t.Fatal(err)
	}
	return string(raw)
}

// signed is request as the member signs it, at the worker's time.
func signed(t *testing.T, request string) string {
	t.Helper()
	return signedBy(t, memberSeed, now(), request)
}

// fakeDesk stands in for a moderation worker's desk: it records each call, as its op and then its values, and gives
// what the test set, or err.
type fakeDesk struct {
	calls    []string
	err      error
	queue    []staff.Queued
	view     staff.CaseView
	ticket   cases.TicketNumber
	evidence staff.Evidence
}

func (d *fakeDesk) record(format string, values ...any) {
	d.calls = append(d.calls, fmt.Sprintf(format, values...))
}

func (d *fakeDesk) Queue(_ context.Context, by string, q staff.Query) ([]staff.Queued, error) {
	d.record("queue %s state=%s class=%s queues=%q", by, q.State, q.Class, q.Queues)
	return d.queue, d.err
}

func (d *fakeDesk) Show(_ context.Context, by string, n cases.TicketNumber) (staff.CaseView, error) {
	d.record("show %s %s", by, n)
	return d.view, d.err
}

func (d *fakeDesk) Approve(_ context.Context, by string, n cases.TicketNumber) error {
	d.record("approve %s %s", by, n)
	return d.err
}

func (d *fakeDesk) Reject(_ context.Context, by string, n cases.TicketNumber, why string) error {
	d.record("reject %s %s why=%s", by, n, why)
	return d.err
}

func (d *fakeDesk) Takedown(_ context.Context, by string, n cases.TicketNumber, why string, banAuthor bool) error {
	d.record("takedown %s %s why=%s banAuthor=%t", by, n, why, banAuthor)
	return d.err
}

func (d *fakeDesk) Ban(_ context.Context, by string, n cases.TicketNumber, why string, ban staff.Ban) error {
	d.record("ban %s %s why=%s %s=%s", by, n, why, ban.Type, ban.Value)
	return d.err
}

func (d *fakeDesk) Vanish(_ context.Context, by string, request nostr.Event) (cases.TicketNumber, error) {
	d.record("vanish %s kind=%d id=%s", by, request.Kind, request.ID)
	return d.ticket, d.err
}

func (d *fakeDesk) Ticket(_ context.Context, by string, n cases.TicketNumber, change staff.Change) error {
	d.record("ticket %s %s to=%s queue=%q", by, n, change.To, change.Queue)
	return d.err
}

func (d *fakeDesk) Evidence(_ context.Context, by string, n cases.TicketNumber, ref cases.SealedRef) (staff.Evidence,
	error) {
	d.record("evidence %s %s ref=%s", by, n, ref)
	return d.evidence, d.err
}

// serve runs a session of requests against desk, for member, each signed by them, and returns what it answered, line
// by line. The seeds of FuzzRequest hold each request.
func serve(t *testing.T, desk staff.Desk, requests ...string) []string {
	t.Helper()
	lines := make([]string, len(requests))
	for index, request := range requests {
		testkit.CheckSeeds(t, "FuzzRequest", []byte(request))
		lines[index] = signed(t, request)
	}
	return serveLines(t, desk, lines...)
}

// serveLines runs a session of lines, as they are, against desk, for member, and returns what it answered, line by
// line.
func serveLines(t *testing.T, desk staff.Desk, lines ...string) []string {
	t.Helper()
	var out strings.Builder
	if err := staff.Serve(t.Context(), strings.NewReader(strings.Join(lines, "\n")+"\n"), &out, session(), now,
		desk); err != nil {
		t.Fatalf("Serve: %v", err)
	}
	answers := strings.Split(strings.TrimSuffix(out.String(), "\n"), "\n")
	if out.Len() == 0 {
		answers = nil
	}
	return answers
}

// The values the tests' requests and answers give.
var (
	number   = cases.TicketNumberOf("report-1")
	vanished = cases.TicketNumberOf("vanish/request")
	key      = strings.Repeat("ab", 32)
)

// filled is text with each {ticket} as number writes it, and {key} as key.
func filled(text string) string {
	return strings.NewReplacer("{ticket}", number.String(), "{vanished}", vanished.String(),
		"{key}", key).Replace(text)
}

// vanishRequest is a request to vanish, signed, as a line gives it.
func vanishRequest(t *testing.T) (nostr.Event, string) {
	t.Helper()
	request, err := nostrtest.NewSigner("vanisher").Sign(t.Context(), nostr.Event{CreatedAt: 1800000000, Kind: 62,
		Tags: [][]string{{"relay", "ALL_RELAYS"}}, Content: "Goodbye"})
	if err != nil {
		t.Fatal(err)
	}
	raw, err := json.Marshal(request)
	if err != nil {
		t.Fatal(err)
	}
	return request, string(raw)
}

// TestEachOpReachesTheDesk: each op's request reaches the desk's method for it, with the values it gives and the
// member the session is for, and its answer gives what the desk gave back: the queue, a case, the ticket of a
// vanishing, the evidence, or plainly that it's done.
func TestEachOpReachesTheDesk(t *testing.T) {
	request, requestLine := vanishRequest(t)
	desk := &fakeDesk{
		queue: []staff.Queued{{Ticket: number, Kind: cases.Report, State: cases.Held, Subject: cases.SubjectAddress,
			Reason: "scam", Class: "standard", Opened: 1800000000, Promise: cases.Resolution, Due: 1801296000,
			Queue: "market"}},
		view: staff.CaseView{Ticket: number, Kind: cases.Report,
			Subject: staff.Subject{Type: cases.SubjectEvent, Value: key}, Reason: "scam", Class: "standard",
			Reporter: true, Evidence: []cases.SealedRef{"ref-1"},
			Due:    staff.Due{Acknowledge: 1800086400, Resolve: 1801296000},
			Trail:  []staff.TrailStep{{State: cases.Received, At: 1800000000}, {State: cases.Held, At: 1800000060}},
			Traces: staff.Traces{Owners: []string{key}}, Queue: "market",
			Runs: []staff.Run{{Number: 1, Why: "scam", Steps: []staff.RunStep{
				{Kind: plans.KindDeny, Started: 1800000010, Done: 1800000011},
				{Kind: plans.KindMove, Started: 1800000060, Failed: 1800000061}}}}},
		ticket:   vanished,
		evidence: staff.Evidence{Ref: "ref-1", Material: []byte("report")},
	}
	tests := []struct {
		request string
		call    string
		answer  string
	}{
		{`{"v":1,"op":"queue"}`, `queue staff:7f3a state= class= queues=[]`,
			`{"v":1,"ok":true,"queue":[{"ticket":"{ticket}","kind":"report","state":"held","subject":"address",` +
				`"reason":"scam","class":"standard","opened":1800000000,"promise":"resolution","due":1801296000,` +
				`"queue":"market"}]}`},
		{`{"v":1,"op":"queue","state":"held","class":"standard","queues":["","market"]}`,
			`queue staff:7f3a state=held class=standard queues=["" "market"]`, ""},
		{`{"v":1,"op":"show","ticket":"{ticket}"}`, `show staff:7f3a {ticket}`,
			`{"v":1,"ok":true,"case":{"ticket":"{ticket}","kind":"report","subject":{"type":"event","value":"{key}"},` +
				`"reason":"scam","class":"standard","reporter":true,"evidence":["ref-1"],` +
				`"due":{"acknowledge":1800086400,"resolve":1801296000},` +
				`"trail":[{"state":"received","at":1800000000},{"state":"held","at":1800000060}],` +
				`"traces":{"owners":["{key}"]},"queue":"market","runs":[{"number":1,"why":"scam","steps":[` +
				`{"kind":"deny","started":1800000010,"done":1800000011},` +
				`{"kind":"move","started":1800000060,"failed":1800000061}]}]}}`},
		{`{"v":1,"op":"approve","ticket":"{ticket}"}`, `approve staff:7f3a {ticket}`, `{"v":1,"ok":true}`},
		{`{"v":1,"op":"reject","ticket":"{ticket}","why":"spam.repeat"}`, `reject staff:7f3a {ticket} why=spam.repeat`,
			`{"v":1,"ok":true}`},
		{`{"v":1,"op":"takedown","ticket":"{ticket}","why":"scam"}`,
			`takedown staff:7f3a {ticket} why=scam banAuthor=false`, `{"v":1,"ok":true}`},
		{`{"v":1,"op":"takedown","ticket":"{ticket}","why":"scam","banAuthor":true}`,
			`takedown staff:7f3a {ticket} why=scam banAuthor=true`, `{"v":1,"ok":true}`},
		{`{"v":1,"op":"ban","ticket":"{ticket}","why":"spam.repeat","ban":{"type":"key","value":"{key}"}}`,
			`ban staff:7f3a {ticket} why=spam.repeat key={key}`, `{"v":1,"ok":true}`},
		{`{"v":1,"op":"ban","ticket":"{ticket}","why":"scam","ban":{"type":"network","value":"2001:db8::/48"}}`,
			`ban staff:7f3a {ticket} why=scam network=2001:db8::/48`, `{"v":1,"ok":true}`},
		{`{"v":1,"op":"vanish","request":` + requestLine + `}`, `vanish staff:7f3a kind=62 id=` + request.ID,
			`{"v":1,"ok":true,"ticket":"{vanished}"}`},
		{`{"v":1,"op":"ticket","ticket":"{ticket}","to":"reviewing"}`, `ticket staff:7f3a {ticket} to=reviewing queue=""`,
			`{"v":1,"ok":true}`},
		{`{"v":1,"op":"ticket","ticket":"{ticket}","queue":"queue.officer"}`,
			`ticket staff:7f3a {ticket} to= queue="queue.officer"`, `{"v":1,"ok":true}`},
		{`{"v":1,"op":"ticket","ticket":"{ticket}","queue":""}`, `ticket staff:7f3a {ticket} to= queue=""`,
			`{"v":1,"ok":true}`},
		{`{"v":1,"op":"evidence","ticket":"{ticket}","ref":"ref-1"}`, `evidence staff:7f3a {ticket} ref=ref-1`,
			`{"v":1,"ok":true,"evidence":{"ref":"ref-1","material":"cmVwb3J0"}}`},
	}
	for _, test := range tests {
		t.Run(test.request, func(t *testing.T) {
			desk.calls = nil
			answers := serve(t, desk, filled(test.request))
			if len(desk.calls) != 1 || desk.calls[0] != filled(test.call) {
				t.Errorf("the desk was called %q, want %q", desk.calls, filled(test.call))
			}
			if want := filled(test.answer); len(answers) != 1 || want != "" && answers[0] != want {
				t.Errorf("answered\n%q\nwant\n%q", answers, want)
			}
		})
	}
}

// TestAnOfflineObjectIsGivenOutSealed: evidence the operator keeps for the law comes out as the store keeps it,
// sealed to the evidence key, with its kind and when it was put, for the holder of the key's private half to open.
func TestAnOfflineObjectIsGivenOutSealed(t *testing.T) {
	desk := &fakeDesk{evidence: staff.Evidence{Ref: "ref-2", Kind: "registration", At: 1800000000,
		Sealed: []byte("sealed")}}
	answers := serve(t, desk, filled(`{"v":1,"op":"evidence","ticket":"{ticket}","ref":"ref-2"}`))
	want := `{"v":1,"ok":true,"evidence":{"ref":"ref-2","kind":"registration","at":1800000000,"sealed":"c2VhbGVk"}}`
	if len(answers) != 1 || answers[0] != want {
		t.Errorf("answered %q, want %q", answers, want)
	}
}

// TestARequestTheProtocolDoesntTakeIsRefused: a request that breaks the protocol is answered with its refusals, each
// at its path, or the problem with the line as a whole, and never reaches the desk; the session goes on, and the next
// request is answered.
func TestARequestTheProtocolDoesntTakeIsRefused(t *testing.T) {
	tests := []struct {
		name    string
		request string
		error   string
	}{
		{"not JSON", `{"v":1,"op":`, string(strict.Syntax)},
		{"another version", `{"v":2,"op":"queue"}`, "$.v: " + string(staff.UnsupportedVersion)},
		{"no version", `{"op":"queue"}`, "$.v: " + string(staff.UnsupportedVersion)},
		{"an op the protocol doesn't have", `{"v":1,"op":"delete"}`, "$.op: " + string(staff.UnknownOp)},
		{"no op", `{"v":1}`, "$.op: " + string(staff.UnknownOp)},
		{"a key the protocol doesn't have", `{"v":1,"op":"queue","limit":5}`, "$.limit: " + string(strict.UnknownKey)},
		{"a value the op doesn't take", `{"v":1,"op":"queue","ticket":"{ticket}"}`,
			"$.ticket: " + string(staff.NotForThisOp)},
		{"a ticket that isn't one", `{"v":1,"op":"show","ticket":"R-1"}`,
			"$.ticket: " + string(cases.NotATicketNumber)},
		{"a ticket a person typed", `{"v":1,"op":"show","ticket":"r1111-1111-1111"}`,
			"$.ticket: " + string(cases.NotATicketNumber)},
		{"no ticket", `{"v":1,"op":"approve"}`, "$.ticket: " + string(staff.NoValue)},
		{"a rejection with no reason", `{"v":1,"op":"reject","ticket":"{ticket}"}`, "$.why: " + string(staff.NoValue)},
		{"a reason that isn't one", `{"v":1,"op":"reject","ticket":"{ticket}","why":"Scam!"}`,
			"$.why: " + string(staff.NotAReason)},
		{"an empty reason", `{"v":1,"op":"takedown","ticket":"{ticket}","why":""}`,
			"$.why: " + string(staff.NotAReason)},
		{"a takedown with no reason", `{"v":1,"op":"takedown","ticket":"{ticket}","banAuthor":true}`,
			"$.why: " + string(staff.NoValue)},
		{"a ban with no reason", `{"v":1,"op":"ban","ticket":"{ticket}","ban":{"type":"key","value":"{key}"}}`,
			"$.why: " + string(staff.NoValue)},
		{"a ban of nothing", `{"v":1,"op":"ban","ticket":"{ticket}","why":"scam"}`, "$.ban: " + string(staff.NoValue)},
		{"a ban of a vanished key",
			`{"v":1,"op":"ban","ticket":"{ticket}","why":"scam","ban":{"type":"vanished","value":"{key}"}}`,
			"$.ban.type: " + string(staff.NotABan)},
		{"a ban of a held event",
			`{"v":1,"op":"ban","ticket":"{ticket}","why":"scam","ban":{"type":"held","value":"{key}"}}`,
			"$.ban.type: " + string(staff.NotABan)},
		{"a ban with no value", `{"v":1,"op":"ban","ticket":"{ticket}","why":"scam","ban":{"type":"key"}}`,
			"$.ban.value: " + string(staff.NoValue)},
		{"a vanishing of no request", `{"v":1,"op":"vanish"}`, "$.request: " + string(staff.NoValue)},
		{"a request that isn't an event", `{"v":1,"op":"vanish","request":{"kind":62}}`, "$.request.id: no value"},
		{"a ticket order that changes nothing", `{"v":1,"op":"ticket","ticket":"{ticket}"}`,
			"$: " + string(staff.OneChange)},
		{"a ticket order that changes two things", `{"v":1,"op":"ticket","ticket":"{ticket}","to":"closed","queue":""}`,
			"$: " + string(staff.OneChange)},
		{"a move to held", `{"v":1,"op":"ticket","ticket":"{ticket}","to":"held"}`, "$.to: " + string(staff.NotAMove)},
		{"a move back to received", `{"v":1,"op":"ticket","ticket":"{ticket}","to":"received"}`,
			"$.to: " + string(staff.NotAMove)},
		{"a queue of decided cases", `{"v":1,"op":"queue","state":"decided"}`,
			"$.state: " + string(staff.NotAwaiting)},
		{"evidence by no reference", `{"v":1,"op":"evidence","ticket":"{ticket}","ref":""}`,
			"$.ref: " + string(staff.NoValue)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			desk := &fakeDesk{}
			answers := serve(t, desk, filled(test.request), `{"v":1,"op":"approve","ticket":"`+number.String()+`"}`)
			if len(answers) != 2 {
				t.Fatalf("answered %q, want the refusal, then the next request's answer", answers)
			}
			var answer struct {
				V     int    `json:"v"`
				OK    bool   `json:"ok"`
				Error string `json:"error"`
			}
			if err := strict.Decode([]byte(answers[0]), &answer); err != nil {
				t.Fatalf("the refusal %q doesn't read: %v", answers[0], err)
			}
			if answer.V != 1 || answer.OK || !strings.Contains(answer.Error, test.error) {
				t.Errorf("answered %q, want a refusal holding %q", answers[0], test.error)
			}
			if len(desk.calls) != 1 || !strings.HasPrefix(desk.calls[0], "approve ") || answers[1] != `{"v":1,"ok":true}` {
				t.Errorf("the desk was called %q and the next request answered %q; want the approval alone, done",
					desk.calls, answers[1])
			}
		})
	}
}

// TestALineTooLongIsRefusedWhole: a line longer than MostLine, or a request longer than MostRequest within a line
// that isn't, is refused as too long, unread, and the session goes on with the line after it.
func TestALineTooLongIsRefusedWhole(t *testing.T) {
	desk := &fakeDesk{}
	longLine := `{"v":1,"op":"queue","class":"` + strings.Repeat("x", staff.MostLine) + `"}`
	longRequest := signed(t, `{"v":1,"op":"queue","class":"`+strings.Repeat("x", staff.MostRequest)+`"}`)
	testkit.CheckSeeds(t, "FuzzServe",
		[]byte(strings.Replace(longLine, strings.Repeat("x", staff.MostLine), lineMarker, 1)+"\n"))
	answers := serveLines(t, desk, longLine, longRequest, signed(t, `{"v":1,"op":"queue"}`))
	want := []string{`{"v":1,"ok":false,"error":"` + string(staff.TooLong) + `"}`,
		`{"v":1,"ok":false,"error":"$.content: ` + string(staff.TooLong) + `"}`, `{"v":1,"ok":true}`}
	if len(answers) != 3 || answers[0] != want[0] || answers[1] != want[1] || answers[2] != want[2] {
		t.Errorf("answered %q, want %q", answers, want)
	}
	if len(desk.calls) != 1 {
		t.Errorf("the desk was called %q, want the last queue alone", desk.calls)
	}
}

// TestAnAnswerTooLongIsRefusedInstead: an answer longer than MostAnswer, which no client reads, isn't written: the
// request is refused with AnswerTooLong instead, and the session goes on with the line after it.
func TestAnAnswerTooLongIsRefusedInstead(t *testing.T) {
	desk := &fakeDesk{evidence: staff.Evidence{Ref: "ref-1", Material: make([]byte, staff.MostAnswer)}}
	answers := serve(t, desk, filled(`{"v":1,"op":"evidence","ticket":"{ticket}","ref":"ref-1"}`),
		filled(`{"v":1,"op":"approve","ticket":"{ticket}"}`))
	want := []string{`{"v":1,"ok":false,"error":"` + string(staff.AnswerTooLong) + `"}`, `{"v":1,"ok":true}`}
	if len(answers) != 2 || answers[0] != want[0] || answers[1] != want[1] {
		lengths := make([]int, len(answers))
		for index, answer := range answers {
			lengths[index] = len(answer)
		}
		t.Errorf("answered lines of %v bytes, want %q", lengths, want)
	}
}

// TestARequestIsTheMembersOwnSigned: each line is an event of the staff channel's kind, with no tags, signed by the
// key of the member the session is for, made within Window of the worker's time, and its content is the request. A
// line that isn't one is refused, each problem at its path, and never reaches the desk; the session goes on, and the
// next request is answered.
func TestARequestIsTheMembersOwnSigned(t *testing.T) {
	approve := filled(`{"v":1,"op":"approve","ticket":"{ticket}"}`)
	event := func(change func(*nostr.Event)) string {
		var e nostr.Event
		if err := json.Unmarshal([]byte(signed(t, approve)), &e); err != nil {
			t.Fatal(err)
		}
		change(&e)
		raw, err := json.Marshal(e)
		if err != nil {
			t.Fatal(err)
		}
		return string(raw)
	}
	resigned := func(change func(*nostr.Event)) string {
		e := nostr.Event{CreatedAt: now().Unix(), Kind: staff.RequestKind, Content: approve}
		change(&e)
		signedEvent, err := nostrtest.NewSigner(memberSeed).Sign(t.Context(), e)
		if err != nil {
			t.Fatal(err)
		}
		raw, err := json.Marshal(signedEvent)
		if err != nil {
			t.Fatal(err)
		}
		return string(raw)
	}
	tests := []struct {
		name  string
		line  string
		error string
	}{
		{"the request itself, unsigned", approve, "$.v: " + string(strict.UnknownKey)},
		{"a request signed by another key", signedBy(t, "intruder", now(), approve),
			"$.pubkey: " + string(staff.NotTheMembers)},
		{"an event of another kind", resigned(func(e *nostr.Event) { e.Kind = 1 }),
			"$.kind: " + string(staff.NotARequest)},
		{"an event with tags", resigned(func(e *nostr.Event) { e.Tags = [][]string{{"p", key}} }),
			"$.tags: " + string(staff.NoTags)},
		{"a request made too long ago", signedBy(t, memberSeed, now().Add(-staff.Window-time.Second), approve),
			"$.created_at: " + string(staff.OutsideWindow)},
		{"a request made too far ahead", signedBy(t, memberSeed, now().Add(staff.Window+time.Second), approve),
			"$.created_at: " + string(staff.OutsideWindow)},
		{"a request changed after it was signed",
			event(func(e *nostr.Event) { e.Content = filled(`{"v":1,"op":"reject","ticket":"{ticket}","why":"scam"}`) }),
			"$.id: " + string(nostr.WrongID)},
		{"a request with another's signature", event(func(e *nostr.Event) {
			var other nostr.Event
			if err := json.Unmarshal([]byte(signed(t, `{"v":1,"op":"queue"}`)), &other); err != nil {
				t.Fatal(err)
			}
			e.Sig = other.Sig
		}), "$.sig: " + string(nostr.BadSignature)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzServe", []byte(test.line+"\n"))
			desk := &fakeDesk{}
			answers := serveLines(t, desk, test.line, signed(t, `{"v":1,"op":"queue"}`))
			if len(answers) != 2 {
				t.Fatalf("answered %q, want the refusal, then the next request's answer", answers)
			}
			var answer struct {
				V     int    `json:"v"`
				OK    bool   `json:"ok"`
				Error string `json:"error"`
			}
			if err := strict.Decode([]byte(answers[0]), &answer); err != nil {
				t.Fatalf("the refusal %q doesn't read: %v", answers[0], err)
			}
			if answer.V != 1 || answer.OK || !strings.Contains(answer.Error, test.error) {
				t.Errorf("answered %q, want a refusal holding %q", answers[0], test.error)
			}
			if len(desk.calls) != 1 || !strings.HasPrefix(desk.calls[0], "queue ") || answers[1] != `{"v":1,"ok":true}` {
				t.Errorf("the desk was called %q and the next request answered %q; want the queue alone",
					desk.calls, answers[1])
			}
		})
	}
	desk := &fakeDesk{}
	edge := []string{signedBy(t, memberSeed, now().Add(-staff.Window), approve),
		signedBy(t, memberSeed, now().Add(staff.Window), approve)}
	testkit.CheckSeeds(t, "FuzzServe", []byte(strings.Join(edge, "\n")))
	if answers := serveLines(t, desk, edge...); len(answers) != 2 || answers[0] != `{"v":1,"ok":true}` ||
		answers[1] != `{"v":1,"ok":true}` {
		t.Errorf("requests made Window before and after the worker's time were answered %q, want both done", answers)
	}
}

// TestADesksFailureIsAnsweredInFixedWords: a desk's refusal comes back in its own words, as a strict.Problem or a
// strict.Errors gives them; any other failure comes back as Failed, so no error's own text, which may name a value,
// leaves the worker.
func TestADesksFailureIsAnsweredInFixedWords(t *testing.T) {
	const refused strict.Problem = "a case held for review is decided by approve or reject"
	tests := []struct {
		err  error
		want string
	}{
		{refused, string(refused)},
		{fmt.Errorf("the plan: %w", refused), string(refused)},
		{strict.Errors{{Path: "$.steps[0].bans[0].value", Problem: plans.BadBanValue}},
			"$.steps[0].bans[0].value: " + string(plans.BadBanValue)},
		{errors.New("open /srv/relay/" + key + ": no such file"), string(staff.Failed)},
	}
	for _, test := range tests {
		desk := &fakeDesk{err: test.err}
		answers := serve(t, desk, filled(`{"v":1,"op":"approve","ticket":"{ticket}"}`))
		want := `{"v":1,"ok":false,"error":` + quoted(t, test.want) + `}`
		if len(answers) != 1 || answers[0] != want {
			t.Errorf("for %v, answered %q, want %q", test.err, answers, want)
		}
	}
}

// quoted is text as a JSON string.
func quoted(t *testing.T, text string) string {
	t.Helper()
	raw, err := json.Marshal(text)
	if err != nil {
		t.Fatal(err)
	}
	return string(raw)
}

// TestTheQueueIsCutAtMostQueued: a queue longer than MostQueued comes back cut there, the soonest due first as the
// desk gave it, and says there's more.
func TestTheQueueIsCutAtMostQueued(t *testing.T) {
	desk := &fakeDesk{}
	for index := range staff.MostQueued + 1 {
		desk.queue = append(desk.queue, staff.Queued{Ticket: cases.TicketNumberOf(fmt.Sprint(index)),
			Kind: cases.Report, State: cases.Acknowledged, Opened: 1800000000})
	}
	answers := serve(t, desk, `{"v":1,"op":"queue"}`)
	var answer struct {
		V     int            `json:"v"`
		OK    bool           `json:"ok"`
		Queue []staff.Queued `json:"queue"`
		More  bool           `json:"more"`
	}
	if len(answers) != 1 {
		t.Fatalf("answered %d lines, want one", len(answers))
	}
	if err := strict.Decode([]byte(answers[0]), &answer); err != nil {
		t.Fatal(err)
	}
	if !answer.OK || len(answer.Queue) != staff.MostQueued || !answer.More ||
		answer.Queue[0].Ticket != desk.queue[0].Ticket {
		t.Errorf("answered %d cases, more %t; want the first %d, and more", len(answer.Queue), answer.More,
			staff.MostQueued)
	}
}

// TestASessionEndsWithItsInput: Serve answers each line as it comes, skipping blank ones, and returns nil once its
// input ends, the last line answered even without its newline; it returns the error of an answer it can't write.
func TestASessionEndsWithItsInput(t *testing.T) {
	desk := &fakeDesk{}
	var out strings.Builder
	lines := "\n" + signed(t, `{"v":1,"op":"queue"}`) + "\n\n" + signed(t, `{"v":1,"op":"queue"}`)
	testkit.CheckSeeds(t, "FuzzServe", []byte(lines))
	if err := staff.Serve(t.Context(), strings.NewReader(lines), &out, session(), now, desk); err != nil {
		t.Fatalf("Serve = %v, want nil at the end of its input", err)
	}
	if out.String() != `{"v":1,"ok":true}`+"\n"+`{"v":1,"ok":true}`+"\n" || len(desk.calls) != 2 {
		t.Errorf("answered %q to %d calls, want two answers to two", out.String(), len(desk.calls))
	}
	err := staff.Serve(t.Context(), strings.NewReader(signed(t, `{"v":1,"op":"queue"}`)+"\n"), failingWriter{},
		session(), now, desk)
	if !errors.Is(err, io.ErrClosedPipe) {
		t.Errorf("Serve to a closed writer = %v, want its error", err)
	}
}

// TestASessionStopsWithItsContext: a session whose context has ended answers nothing more and returns the context's
// error, so a worker that stops ends its sessions.
func TestASessionStopsWithItsContext(t *testing.T) {
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	desk := &fakeDesk{}
	var out strings.Builder
	if err := staff.Serve(ctx, strings.NewReader(signed(t, `{"v":1,"op":"queue"}`)+"\n"), &out, session(), now,
		desk); !errors.Is(err, context.Canceled) {
		t.Errorf("Serve = %v, want the context's end", err)
	}
	if out.Len() != 0 || len(desk.calls) != 0 {
		t.Errorf("answered %q to %d calls after the context ended, want nothing", out.String(), len(desk.calls))
	}
}

// failingWriter is a writer whose reader has gone.
type failingWriter struct{}

func (failingWriter) Write([]byte) (int, error) {
	return 0, io.ErrClosedPipe
}

// TestRefuseAnswersAWholeSession: Refuse writes the one answer that refuses a session before its first request, in
// the words Serve gives a desk's refusal, so a transport that checks what opens a session answers in the protocol.
func TestRefuseAnswersAWholeSession(t *testing.T) {
	const notAMember strict.Problem = "not a member of staff"
	tests := []struct {
		err  error
		want string
	}{
		{notAMember, `{"v":1,"ok":false,"error":"not a member of staff"}` + "\n"},
		{strict.Errors{{Path: "$.v", Problem: staff.UnsupportedVersion}},
			`{"v":1,"ok":false,"error":` + quoted(t, "$.v: "+string(staff.UnsupportedVersion)) + "}\n"},
		{errors.New("read unix /run/" + key + ": reset"), `{"v":1,"ok":false,"error":"` + string(staff.Failed) +
			`"}` + "\n"},
	}
	for _, test := range tests {
		var out strings.Builder
		if err := staff.Refuse(&out, test.err); err != nil || out.String() != test.want {
			t.Errorf("Refuse(%v) wrote %q (%v), want %q", test.err, out.String(), err, test.want)
		}
	}
	if err := staff.Refuse(failingWriter{}, notAMember); !errors.Is(err, io.ErrClosedPipe) {
		t.Errorf("Refuse to a closed writer = %v, want its error", err)
	}
}
