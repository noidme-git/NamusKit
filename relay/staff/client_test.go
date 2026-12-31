package staff_test

import (
	"context"
	"errors"
	"fmt"
	"io"
	"reflect"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/seal/sealtest"
	"github.com/noidme-git/NamusKit/relay/staff"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// connected is a client whose session desk serves, for member, over a pipe each way, as the worker's staff channel
// would; it ends with the test.
func connected(t *testing.T, desk staff.Desk) *staff.Client {
	t.Helper()
	requests, toWorker := io.Pipe()
	fromWorker, answers := io.Pipe()
	ctx, cancel := context.WithCancel(context.Background())
	served := make(chan error, 1)
	go func() {
		served <- staff.Serve(ctx, requests, answers, session(), now, desk)
		_ = answers.Close()
	}()
	t.Cleanup(func() {
		cancel()
		_ = toWorker.Close()
		if err := <-served; err != nil && !errors.Is(err, context.Canceled) {
			t.Errorf("Serve: %v", err)
		}
	})
	return staff.NewClient(fromWorker, toWorker, sealtest.NewHolder(memberSeed), now)
}

// TestAClientCarriesEachOp: each of the client's ops reaches the desk's method for it, for the member, with the values
// it gives, and comes back with what the desk gave back: the queue, a case, the ticket of a vanishing, the evidence,
// or plainly that it's done.
func TestAClientCarriesEachOp(t *testing.T) {
	request, _ := vanishRequest(t)
	desk := &fakeDesk{
		queue: []staff.Queued{{Ticket: number, Kind: cases.Report, State: cases.Held, Subject: cases.SubjectAddress,
			Reason: "scam", Class: "standard", Opened: 1800000000, Promise: cases.Resolution, Due: 1801296000,
			Queue: "market"}},
		view: staff.CaseView{Ticket: number, Kind: cases.Report,
			Subject: staff.Subject{Type: cases.SubjectEvent, Value: key}, Reason: "scam", Reporter: true,
			Evidence: []cases.SealedRef{"ref-1"}, Due: staff.Due{Acknowledge: 1800086400},
			Trail:  []staff.TrailStep{{State: cases.Received, At: 1800000000}},
			Traces: staff.Traces{Owners: []string{key}}},
		ticket:   vanished,
		evidence: staff.Evidence{Ref: "ref-2", Kind: "registration", At: 1800000000, Sealed: []byte("sealed")},
	}
	client := connected(t, desk)
	ctx := t.Context()
	tests := []struct {
		name string
		call string
		run  func() (any, error)
		want any
	}{
		{"queue", `queue staff:7f3a state=held class=standard queues=["" "market"]`, func() (any, error) {
			queue, more, err := client.Queue(ctx, staff.Query{State: cases.Held, Class: "standard",
				Queues: []string{"", "market"}})
			if more {
				t.Error("the queue says there's more")
			}
			return queue, err
		}, desk.queue},
		{"show", `show staff:7f3a {ticket}`, func() (any, error) { return client.Show(ctx, number) }, desk.view},
		{"approve", `approve staff:7f3a {ticket}`, func() (any, error) { return nil, client.Approve(ctx, number) }, nil},
		{"reject", `reject staff:7f3a {ticket} why=spam.repeat`, func() (any, error) {
			return nil, client.Reject(ctx, number, "spam.repeat")
		}, nil},
		{"takedown", `takedown staff:7f3a {ticket} why=scam banAuthor=true`, func() (any, error) {
			return nil, client.Takedown(ctx, number, "scam", true)
		}, nil},
		{"ban", `ban staff:7f3a {ticket} why=scam network=2001:db8::/48`, func() (any, error) {
			return nil, client.Ban(ctx, number, "scam", staff.Ban{Type: bans.Network, Value: "2001:db8::/48"})
		}, nil},
		{"vanish", `vanish staff:7f3a kind=62 id=` + request.ID, func() (any, error) {
			return client.Vanish(ctx, request)
		}, vanished},
		{"a move", `ticket staff:7f3a {ticket} to=reviewing queue=""`, func() (any, error) {
			return nil, client.Ticket(ctx, number, staff.Change{To: cases.Reviewing})
		}, nil},
		{"a referral to the general queue", `ticket staff:7f3a {ticket} to= queue=""`, func() (any, error) {
			return nil, client.Ticket(ctx, number, staff.Change{})
		}, nil},
		{"evidence", `evidence staff:7f3a {ticket} ref=ref-2`, func() (any, error) {
			return client.Evidence(ctx, number, "ref-2")
		}, desk.evidence},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			desk.calls = nil
			got, err := test.run()
			if err != nil {
				t.Fatalf("%s: %v", test.name, err)
			}
			if len(desk.calls) != 1 || desk.calls[0] != filled(test.call) {
				t.Errorf("the desk was called %q, want %q", desk.calls, filled(test.call))
			}
			if test.want != nil && !reflect.DeepEqual(got, test.want) {
				t.Errorf("gave back %+v, want %+v", got, test.want)
			}
		})
	}
}

// TestAClientSignsEachRequest: what a client sends is one line a request, an event of the staff channel's kind with
// no tags, made at its time, signed by the member's key, whose content is the request as the protocol writes it.
func TestAClientSignsEachRequest(t *testing.T) {
	var sent strings.Builder
	holder := sealtest.NewHolder(memberSeed)
	client := staff.NewClient(strings.NewReader(`{"v":1,"ok":true}`+"\n"), &sent, holder, now)
	if err := client.Takedown(t.Context(), number, "scam", true); err != nil {
		t.Fatalf("Takedown: %v", err)
	}
	line, isLine := strings.CutSuffix(sent.String(), "\n")
	if !isLine || strings.Contains(line, "\n") {
		t.Fatalf("sent %q, want one line", sent.String())
	}
	event, err := nostr.ParseEvent([]byte(line))
	if err != nil {
		t.Fatalf("the line isn't an event: %v", err)
	}
	want := `{"v":1,"op":"takedown","ticket":"` + number.String() + `","why":"scam","banAuthor":true}`
	if event.Kind != staff.RequestKind || event.PubKey != holder.PublicKey() || event.CreatedAt != now().Unix() ||
		len(event.Tags) != 0 || event.Content != want || event.Verify() != nil {
		t.Errorf("sent %+v; want an event of kind %d by the member, made now, with no tags, holding %s, that verifies",
			event, staff.RequestKind, want)
	}
}

// TestAClientSendsNothingTheProtocolRefuses: a request the protocol refuses, such as a takedown or a ban with no
// reason, the client refuses itself, in the protocol's words, at its path in the request: it signs nothing and sends
// nothing.
func TestAClientSendsNothingTheProtocolRefuses(t *testing.T) {
	long, err := nostrtest.NewSigner("vanisher").Sign(t.Context(), nostr.Event{CreatedAt: 1800000000, Kind: 62,
		Tags: [][]string{{"relay", "ALL_RELAYS"}}, Content: strings.Repeat("x", staff.MostRequest)})
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name  string
		send  func(*staff.Client) error
		error string
	}{
		{"a takedown with no reason", func(c *staff.Client) error {
			return c.Takedown(t.Context(), number, "", true)
		}, "$.why: " + string(staff.NoValue)},
		{"a ban with no reason", func(c *staff.Client) error {
			return c.Ban(t.Context(), number, "", staff.Ban{Type: bans.Key, Value: key})
		}, "$.why: " + string(staff.NoValue)},
		{"a rejection for a reason that isn't one", func(c *staff.Client) error {
			return c.Reject(t.Context(), number, "Scam!")
		}, "$.why: " + string(staff.NotAReason)},
		{"a ban of a held event", func(c *staff.Client) error {
			return c.Ban(t.Context(), number, "scam", staff.Ban{Type: bans.Held, Value: key})
		}, "$.ban.type: " + string(staff.NotABan)},
		{"a move to held", func(c *staff.Client) error {
			return c.Ticket(t.Context(), number, staff.Change{To: cases.Held})
		}, "$.to: " + string(staff.NotAMove)},
		{"evidence by no reference", func(c *staff.Client) error {
			_, err := c.Evidence(t.Context(), number, "")
			return err
		}, "$.ref: " + string(staff.NoValue)},
		{"a request longer than a request may be", func(c *staff.Client) error {
			_, err := c.Vanish(t.Context(), long)
			return err
		}, "$.content: " + string(staff.TooLong)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var sent strings.Builder
			holder := sealtest.NewHolder(memberSeed)
			holder.FailWith(errors.New("the test's holder signs nothing in this test"))
			err := test.send(staff.NewClient(strings.NewReader(""), &sent, holder, now))
			if refusals, isRefusals := errors.AsType[strict.Errors](err); !isRefusals ||
				!strings.Contains(refusals.Error(), test.error) {
				t.Errorf("= %v, want the refusal %q", err, test.error)
			}
			if sent.Len() != 0 {
				t.Errorf("sent %q, want nothing", sent.String())
			}
		})
	}
}

// TestAWorkersRefusalComesBackInItsWords: the worker's refusal of a request comes back as a Refusal in the worker's
// words, the desk's own problem among them, and the session goes on.
func TestAWorkersRefusalComesBackInItsWords(t *testing.T) {
	const held strict.Problem = "a case held for review: approve or reject decides it"
	desk := &fakeDesk{err: held}
	client := connected(t, desk)
	err := client.Ticket(t.Context(), number, staff.Change{To: cases.Closed})
	if refusal, isRefusal := errors.AsType[staff.Refusal](err); !isRefusal || string(refusal) != string(held) {
		t.Errorf("Ticket = %v, want the refusal %q", err, held)
	}
	desk.err = nil
	if err := client.Approve(t.Context(), number); err != nil {
		t.Errorf("the next request = %v, want it done", err)
	}
}

// TestAHolderThatCantSignSendsNothing: a request the member's holder can't sign comes back with the holder's error,
// and nothing is sent.
func TestAHolderThatCantSignSendsNothing(t *testing.T) {
	var sent strings.Builder
	holder := sealtest.NewHolder(memberSeed)
	failure := errors.New("the holder's key is on a device that isn't there")
	holder.FailWith(failure)
	client := staff.NewClient(strings.NewReader(`{"v":1,"ok":true}`+"\n"), &sent, holder, now)
	if err := client.Approve(t.Context(), number); !errors.Is(err, failure) {
		t.Errorf("Approve = %v, want the holder's error", err)
	}
	if sent.Len() != 0 {
		t.Errorf("sent %q, want nothing", sent.String())
	}
}

// TestASessionThatBreaksStopsTheClient: an answer that isn't one the protocol gives, or a session that ends before the
// worker answers, comes back as NotAnAnswer or NoAnswer, and the client sends nothing more: each later request comes
// back with the same problem.
func TestASessionThatBreaksStopsTheClient(t *testing.T) {
	tests := []struct {
		name    string
		answers string
		want    strict.Problem
	}{
		{"an answer that isn't JSON", "approved\n", staff.NotAnAnswer},
		{"an answer of another version", `{"v":2,"ok":true}` + "\n", staff.NotAnAnswer},
		{"an answer with a key the protocol doesn't have", `{"v":1,"ok":true,"note":"x"}` + "\n", staff.NotAnAnswer},
		{"a show answered with no case", `{"v":1,"ok":true}` + "\n", staff.NotAnAnswer},
		{"no answer", "", staff.NoAnswer},
		{"half an answer", `{"v":1,"ok":tr`, staff.NoAnswer},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzAnswer", []byte(test.answers))
			var sent strings.Builder
			client := staff.NewClient(strings.NewReader(test.answers), &sent, sealtest.NewHolder(memberSeed), now)
			if _, err := client.Show(t.Context(), number); !errors.Is(err, test.want) {
				t.Errorf("Show = %v, want %q", err, test.want)
			}
			sentFirst := sent.Len()
			if err := client.Approve(t.Context(), number); !errors.Is(err, test.want) {
				t.Errorf("the next request = %v, want %q again", err, test.want)
			}
			if sent.Len() != sentFirst {
				t.Errorf("sent %q after the session broke, want nothing more", sent.String()[sentFirst:])
			}
		})
	}
}

// TestAnAnswerToAnotherRequestStopsTheClient: an answer that's one the protocol gives, but not to the request the
// client sent, stops it as any other line would: another case than the one asked for, or another piece of evidence, so
// a member never decides one case by what another holds; and a queue longer than the protocol gives, or one that says
// there are more cases while it could hold them.
func TestAnAnswerToAnotherRequestStopsTheClient(t *testing.T) {
	queue := func(length int, more bool) string {
		return fmt.Sprintf(`{"v":1,"ok":true,"queue":[%s],"more":%t}`,
			strings.TrimSuffix(strings.Repeat(queuedCase+",", length), ","), more)
	}
	show := func(c *staff.Client) error { _, err := c.Show(t.Context(), number); return err }
	evidence := func(c *staff.Client) error { _, err := c.Evidence(t.Context(), number, "ref-1"); return err }
	cases := func(c *staff.Client) error { _, _, err := c.Queue(t.Context(), staff.Query{}); return err }
	tests := []struct {
		name   string
		ask    func(*staff.Client) error
		answer string
		isIts  bool // whether it's an answer to the request
	}{
		{"the case asked for", show, `{"v":1,"ok":true,"case":{"ticket":"{ticket}","kind":"report","trail":[]}}`, true},
		{"another case", show, `{"v":1,"ok":true,"case":{"ticket":"{vanished}","kind":"report","trail":[]}}`, false},
		{"the evidence asked for", evidence, `{"v":1,"ok":true,"evidence":{"ref":"ref-1","material":"eA=="}}`, true},
		{"another piece of evidence", evidence, `{"v":1,"ok":true,"evidence":{"ref":"ref-2","material":"eA=="}}`, false},
		{"the most cases a queue gives, and more", cases, queue(staff.MostQueued, true), true},
		{"a case more than the most", cases, queue(staff.MostQueued+1, true), false},
		{"more cases, with fewer than the most", cases, queue(staff.MostQueued-1, true), false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzAnswer", []byte(strings.Replace(filled(test.answer),
				strings.Repeat(queuedCase+",", staff.MostQueued-1), casesMarker, 1)+"\n"+`{"v":1,"ok":true}`+"\n"))
			client := staff.NewClient(strings.NewReader(filled(test.answer)+"\n"+`{"v":1,"ok":true}`+"\n"), io.Discard,
				sealtest.NewHolder(memberSeed), now)
			want := error(nil)
			if !test.isIts {
				want = staff.NotAnAnswer
			}
			if err := test.ask(client); err != want {
				t.Errorf("got %v, want %v", err, want)
			}
			if err := client.Approve(t.Context(), number); err != want {
				t.Errorf("the next request: got %v, want %v", err, want)
			}
		})
	}
}

// endlessAnswer reads as an answer whose evidence never ends, counting what it gave.
type endlessAnswer struct {
	given int
}

func (e *endlessAnswer) Read(p []byte) (int, error) {
	const head = `{"v":1,"ok":true,"evidence":{"ref":"r","material":"`
	for index := range p {
		p[index] = 'A'
		if e.given+index < len(head) {
			p[index] = head[e.given+index]
		}
	}
	e.given += len(p)
	return len(p), nil
}

// TestAClientsAnswersAreBounded: an answer longer than MostAnswer is AnswerTooLong, read no further than just past it,
// and the client stops.
func TestAClientsAnswersAreBounded(t *testing.T) {
	answer := &endlessAnswer{}
	client := staff.NewClient(answer, io.Discard, sealtest.NewHolder(memberSeed), now)
	if _, err := client.Evidence(t.Context(), number, "r"); !errors.Is(err, staff.AnswerTooLong) {
		t.Errorf("Evidence = %v, want %q", err, staff.AnswerTooLong)
	}
	if err := client.Approve(t.Context(), number); !errors.Is(err, staff.AnswerTooLong) {
		t.Errorf("the next request = %v, want %q again", err, staff.AnswerTooLong)
	}
	if answer.given > staff.MostAnswer+1<<20 {
		t.Errorf("read %d bytes of the answer, want no more than just past %d", answer.given, staff.MostAnswer)
	}
}
