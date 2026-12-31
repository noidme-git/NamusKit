package staff_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/seal/sealtest"
	"github.com/noidme-git/NamusKit/relay/staff"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The markers a seed gives in place of text too long to keep in a file: "$LINE" for MostLine bytes, "$REQUEST" for
// MostRequest, and "$CASES" for one case fewer than the most a queue gives, a comma after each.
const (
	lineMarker    = "$LINE"
	requestMarker = "$REQUEST"
	casesMarker   = "$CASES"
)

// queuedCase is a case in a queue, as an answer gives it.
var queuedCase = `{"ticket":"` + number.String() + `","kind":"report","state":"held","opened":1800000000}`

// lengthened is seed with each marker replaced by the text it stands for.
func lengthened(seed []byte) []byte {
	return []byte(strings.NewReplacer(lineMarker, strings.Repeat("x", staff.MostLine),
		requestMarker, strings.Repeat("x", staff.MostRequest),
		casesMarker, strings.Repeat(queuedCase+",", staff.MostQueued-1)).Replace(string(seed)))
}

// echoDesk is a fakeDesk that gives back the case and the evidence it's asked for, so each of its answers is one to
// its request.
type echoDesk struct {
	fakeDesk
}

func (d *echoDesk) Show(ctx context.Context, by string, n cases.TicketNumber) (staff.CaseView, error) {
	_, err := d.fakeDesk.Show(ctx, by, n)
	return staff.CaseView{Ticket: n}, err
}

func (d *echoDesk) Evidence(ctx context.Context, by string, n cases.TicketNumber, ref cases.SealedRef) (staff.Evidence,
	error) {
	_, err := d.fakeDesk.Evidence(ctx, by, n, ref)
	return staff.Evidence{Ref: ref}, err
}

// answered is an answer as encoding/json reads its line, with none of the protocol's rules.
type answered struct {
	V        int
	OK       bool
	Error    string
	Queue    []staff.Queued
	More     bool
	Case     *staff.CaseView
	Ticket   *cases.TicketNumber
	Evidence *staff.Evidence
}

// served runs a session of stream against desk, for member, and returns its answers, each checked to be one line the
// protocol gives: at most MostAnswer bytes, of its version, and done with no words or refused with some.
func served(t *testing.T, desk staff.Desk, stream []byte) []answered {
	t.Helper()
	var out bytes.Buffer
	if err := staff.Serve(t.Context(), bytes.NewReader(stream), &out, session(), now, desk); err != nil {
		t.Fatalf("Serve: %v", err)
	}
	if out.Len() > 0 && !bytes.HasSuffix(out.Bytes(), []byte("\n")) {
		t.Errorf("the answers %q don't end with a newline", out.Bytes())
	}
	var answers []answered
	for line := range bytes.Lines(out.Bytes()) {
		var a answered
		if err := json.Unmarshal(line, &a); err != nil || len(line)-1 > staff.MostAnswer || a.V != staff.Version ||
			a.OK != (a.Error == "") {
			t.Errorf("answered %.200q (%v), which isn't an answer the protocol gives", line, err)
		}
		answers = append(answers, a)
	}
	return answers
}

// FuzzServe reads any bytes as a whole session, and holds Serve to its doc, apart from its code: one answer for each
// line that isn't blank, in order, and none for a blank one; a line reaches the desk once, and is done, or it doesn't,
// and is refused; and one that reaches it is an event of the staff channel's kind, with no tags, signed by the member
// the session is for, within Window of the worker's time. Its seeds hold every line a unit table sends as it is, those
// longer than MostLine by the marker of what makes them so.
func FuzzServe(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(), nil, []byte("\n \r\n\t\n"), []byte(lineMarker), []byte(lineMarker+"\n\n{}\n"),
		[]byte("\x00\n\xff\n[]\nnull"))
	f.Fuzz(func(t *testing.T, seed []byte) {
		stream := lengthened(seed)
		desk := &echoDesk{}
		answers := served(t, desk, stream)
		calls := 0
		for line := range bytes.Lines(stream) {
			line = bytes.TrimSuffix(line, []byte("\n"))
			if len(line) <= staff.MostLine && len(bytes.TrimSpace(line)) == 0 {
				continue
			}
			if len(answers) == 0 {
				t.Fatalf("the line %.200q got no answer", line)
			}
			isDone := answers[0].OK
			answers = answers[1:]
			if !isDone {
				continue
			}
			calls++
			var event nostr.Event
			err := json.Unmarshal(line, &event)
			skew := now().Sub(time.Unix(event.CreatedAt, 0)).Abs()
			if err != nil || len(line) > staff.MostLine || event.Kind != staff.RequestKind || len(event.Tags) != 0 ||
				len(event.Content) > staff.MostRequest || event.PubKey != session().Key || skew > staff.Window ||
				event.Verify() != nil {
				t.Errorf("did what %.200q asks", line)
			}
		}
		if len(answers) != 0 {
			t.Errorf("gave %d answers more than the session's lines", len(answers))
		}
		if len(desk.calls) != calls {
			t.Errorf("called the desk %q for %d lines done", desk.calls, calls)
		}
	})
}

// asked is a request's values as encoding/json reads them, with none of the protocol's rules.
type asked struct {
	Op        string
	Ticket    string
	State     cases.State
	Class     string
	Queues    []string
	Why       string
	BanAuthor bool
	Ban       staff.Ban
	Request   json.RawMessage
	To        cases.State
	Queue     string
	Ref       cases.SealedRef
}

// send has client send the request a gives, and returns its error, and whether a client can be asked for it: an op
// the protocol has, with a ticket and an event that are ones, since a client takes no text for either.
func (a asked) send(t *testing.T, client *staff.Client) (error, bool) {
	var n cases.TicketNumber
	switch a.Op {
	case "queue", "vanish":
	default:
		if n.UnmarshalText([]byte(a.Ticket)) != nil {
			return nil, false
		}
	}
	ctx := t.Context()
	var err error
	switch a.Op {
	case "queue":
		_, _, err = client.Queue(ctx, staff.Query{State: a.State, Class: a.Class, Queues: a.Queues})
	case "show":
		_, err = client.Show(ctx, n)
	case "approve":
		err = client.Approve(ctx, n)
	case "reject":
		err = client.Reject(ctx, n, a.Why)
	case "takedown":
		err = client.Takedown(ctx, n, a.Why, a.BanAuthor)
	case "ban":
		err = client.Ban(ctx, n, a.Why, a.Ban)
	case "vanish":
		request, notAnEvent := nostr.ParseEvent(a.Request)
		if notAnEvent != nil {
			return nil, false
		}
		_, err = client.Vanish(ctx, request)
	case "ticket":
		err = client.Ticket(ctx, n, staff.Change{To: a.To, Queue: a.Queue})
	case "evidence":
		_, err = client.Evidence(ctx, n, a.Ref)
	default:
		return nil, false
	}
	return err, true
}

// worker is a worker's end of a client's session, in one goroutine: each line the client writes, it serves with desk
// at once, and gives the answer as the client reads it.
type worker struct {
	t       *testing.T
	desk    staff.Desk
	sent    int
	answers bytes.Buffer
}

func (w *worker) Write(line []byte) (int, error) {
	w.sent++
	return len(line), staff.Serve(w.t.Context(), bytes.NewReader(line), &w.answers, session(), now, w.desk)
}

func (w *worker) Read(p []byte) (int, error) {
	return w.answers.Read(p)
}

// FuzzRequest signs any bytes that are text as a request the member makes, and holds the protocol's two ends to each
// other: the request gets exactly one answer; done, it reached the desk once, by the op it names, and a client asked
// for the values it gives sends them so that they reach the desk as the same call; refused, it never did. And a client
// asked for the values of any request either refuses it in strict's bounds, signing and sending nothing, or sends one
// the protocol takes: it never sends one the worker refuses. Its seeds hold every request a unit table signs.
func FuzzRequest(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(), nil, []byte(`{"v":1,"op":"queue","class":"`+requestMarker+`"}`),
		[]byte(`{"v":1,"op":"queue","state":"$KEY","class":"$NSEC","queues":["$PEM","$BEARER"]}`),
		[]byte(filled(`{"v":1,"op":"ban","ticket":"{ticket}","why":"$BEARER","ban":{"type":"$KEY","value":"$KEY"}}`)),
		[]byte(filled(`{"v":1,"op":"evidence","ticket":"{ticket}","ref":"\u2028<&>"}`)),
		[]byte(filled(`{"v":1,"op":"ticket","ticket":"{ticket}","to":null,"queue":"\u0000"}`)))
	f.Fuzz(func(t *testing.T, seed []byte) {
		request := testkit.PlantKeys(lengthened(seed))
		direct := &echoDesk{}
		answers := served(t, direct, []byte(signed(t, string(request))))
		if len(answers) != 1 {
			t.Fatalf("the request got %d answers, want one", len(answers))
		}
		var a asked
		readErr := json.Unmarshal(request, &a)
		isDone := answers[0].OK
		if isDone != (len(direct.calls) == 1) || len(direct.calls) > 1 ||
			isDone && (readErr != nil || !strings.HasPrefix(direct.calls[0], a.Op+" "+member)) {
			t.Fatalf("answered %+v, having called the desk %q", answers[0], direct.calls)
		}
		if readErr != nil {
			return
		}

		w := &worker{t: t, desk: &echoDesk{}}
		err, isOne := a.send(t, staff.NewClient(w, w, sealtest.NewHolder(memberSeed), now))
		calls := w.desk.(*echoDesk).calls
		switch {
		case !isOne:
			if isDone {
				t.Errorf("did a request no client can be asked for: %q", direct.calls)
			}
		case err != nil:
			// A client may write a request longer than its values came, as it escapes them, and refuse it for that.
			testkit.CheckRefusal(t, err)
			if w.sent != 0 || isDone && !strings.Contains(err.Error(), string(staff.TooLong)) {
				t.Errorf("a client refused it with %v, having sent %d lines; the worker answered %+v", err, w.sent,
					answers[0])
			}
		case w.sent != 1 || len(calls) != 1 || isDone && !slices.Equal(calls, direct.calls):
			t.Errorf("sent by a client, %d lines called the desk %q; want %q", w.sent, calls, direct.calls)
		}
	})
}

// FuzzAnswer reads any bytes as what the worker sends back, for each op, and holds the client to its doc, apart from
// its code: a whole line that's one JSON object, with no key twice, of the protocol's version, gives the worker's
// words as a Refusal, or is done, with what the op gives back alone; anything else is NotAnAnswer, or NoAnswer when
// it ends before its newline, and gives nothing. After a refusal the session goes on; after a problem, the client
// sends nothing more. Its seeds hold every answer a unit table gives.
func FuzzAnswer(f *testing.F) {
	ticket := number.String()
	testkit.CheckSeeds(f, f.Name(), []byte("\n"), []byte(`{"v":1,"ok":false,"error":"$KEY"}`+"\n"),
		[]byte(`{"v":1,"ok":false}`+"\n"), []byte(`{"v":1,"ok":true,"error":"x"}`+"\n"),
		[]byte(`{"v":1,"ok":false,"error":"x","ticket":"`+ticket+`"}`+"\n"),
		[]byte(`{"v":1,"ok":true,"ok":false,"error":"x"}`+"\n"), []byte(`{"v":1,"ok":true}{}`+"\n"),
		[]byte(`{"v":1,"ok":true,"queue":[],"more":true}`+"\n"), []byte(`{"v":1,"ok":true,"ticket":"`+ticket+`"}`+"\n"),
		[]byte(`{"v":1,"ok":true,"case":{"ticket":"`+ticket+`","kind":"report","trail":[]},"more":true}`+"\n"))
	f.Fuzz(func(t *testing.T, seed []byte) {
		sent := testkit.PlantKeys(lengthened(seed))
		line, _, isWhole := bytes.Cut(sent, []byte("\n"))
		read := testkit.ReadJSON(line)
		var a answered
		isAnswer := json.Unmarshal(line, &a) == nil && read.IsOneValue && !read.HasDuplicateKey && a.V == staff.Version
		for op, ask := range map[string]func(*staff.Client) (answered, error){
			"queue": func(c *staff.Client) (got answered, err error) {
				got.Queue, got.More, err = c.Queue(t.Context(), staff.Query{})
				return got, err
			},
			"show": func(c *staff.Client) (answered, error) {
				view, err := c.Show(t.Context(), number)
				return answered{Case: given(view)}, err
			},
			"approve": func(c *staff.Client) (answered, error) {
				return answered{}, c.Approve(t.Context(), number)
			},
			"vanish": func(c *staff.Client) (answered, error) {
				ticket, err := c.Vanish(t.Context(), nostr.Event{ID: key, PubKey: key, Kind: 62,
					Sig: strings.Repeat(key, 2)})
				return answered{Ticket: given(ticket)}, err
			},
			"evidence": func(c *staff.Client) (answered, error) {
				evidence, err := c.Evidence(t.Context(), number, "ref-1")
				return answered{Evidence: given(evidence)}, err
			},
		} {
			var out bytes.Buffer
			client := staff.NewClient(bytes.NewReader(sent), &out, sealtest.NewHolder(memberSeed), now)
			got, err := ask(client)
			refusal, isRefusal := errors.AsType[staff.Refusal](err)
			want := answered{V: got.V, Queue: a.Queue, More: a.More, Case: a.Case, Ticket: a.Ticket, Evidence: a.Evidence}
			switch {
			case err == nil:
				got.V = want.V
				if !isWhole || !isAnswer || !a.OK || a.Error != "" || !reflect.DeepEqual(got, want) ||
					op == "show" && a.Case.Ticket != number || op == "evidence" && a.Evidence.Ref != "ref-1" ||
					len(a.Queue) > staff.MostQueued || a.More && len(a.Queue) < staff.MostQueued {
					t.Errorf("%s: took %q as %+v", op, line, got)
				}
			case isRefusal:
				if !isWhole || !isAnswer || a.OK || refusal == "" || string(refusal) != a.Error ||
					!reflect.DeepEqual(want, answered{}) {
					t.Errorf("%s: took %q as the refusal %q", op, line, refusal)
				}
			case isWhole && err != staff.NotAnAnswer || !isWhole && err != staff.NoAnswer:
				t.Errorf("%s: read %q as %v", op, line, err)
			}
			if err != nil && !reflect.DeepEqual(got, answered{}) {
				t.Errorf("%s: gave %+v with %v", op, got, err)
			}
			first := out.Len()
			next := client.Approve(t.Context(), number)
			if isStopped := err != nil && !isRefusal; isStopped != (out.Len() == first) || isStopped && next != err {
				t.Errorf("%s: read as %v, then sent %d bytes more, with %v", op, err, out.Len()-first, next)
			}
		}
	})
}

// given is a pointer to value, or nil when it's zero.
func given[Value any](value Value) *Value {
	if reflect.ValueOf(value).IsZero() {
		return nil
	}
	return &value
}
