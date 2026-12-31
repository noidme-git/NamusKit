package staff

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The problems that stop a client, beside AnswerTooLong. Each says what's wrong with the session, never with what.
const (
	// NotAnAnswer is a line from the worker that isn't an answer the protocol gives to the request it answers, one
	// that gives another case, or another piece of evidence, than the request asks for among them.
	NotAnAnswer strict.Problem = "not an answer the staff channel gives"
	// NoAnswer is a session that ended, or broke, before the worker's answer came whole.
	NoAnswer strict.Problem = "the session ended before the worker answered"
)

// Refusal is the worker's refusal of a request, in its words: the request's refusals, as "path: problem", a problem
// its desk gave, or Failed.
type Refusal string

// Error gives the refusal's words.
func (r Refusal) Error() string {
	return string(r)
}

// Client is a member's end of a session. Each request it's asked to send, it checks with the protocol's own rules,
// signs with the member's key, and writes as one line; then it reads the worker's answer. A request the protocol
// refuses, the client refuses itself, in the protocol's words, and signs and sends nothing; one the worker refuses
// comes back as a Refusal, and the session goes on. A line from the worker that isn't an answer the protocol gives to
// the request, one longer than MostAnswer, or a session that ends before its answer, stops the client: it sends nothing
// more, and each later request comes back with that problem. Its requests go one at a time, in the order they're asked
// for; several goroutines may share a client.
type Client struct {
	signer nostr.Signer
	now    func() time.Time

	lock    sync.Mutex
	answers *bufio.Reader
	out     io.Writer
	stopped error // the problem that stopped the client; nil while it runs
}

// NewClient returns a client for the session whose answers in gives and whose requests out takes, such as the
// standard output and input of the command that opens it over SSH. signer holds the member's key, such as a
// seal.KeyHolder on their own machine, and now is the time each request is made at. A request's ctx bounds its
// signing; a read that waits for an answer ends as in does, so whoever ends the session ends in, as a command's
// output ends as the command does.
func NewClient(in io.Reader, out io.Writer, signer nostr.Signer, now func() time.Time) *Client {
	return &Client{signer: signer, now: now, answers: bufio.NewReaderSize(in, 64<<10), out: out}
}

// Queue gives the cases q matches that await a decision, the soonest due first, at most MostQueued of them, and
// whether there are more.
func (c *Client) Queue(ctx context.Context, q Query) ([]Queued, bool, error) {
	w := wireRequest{Op: new(OpQueue)}
	if q.State != "" {
		w.State = &q.State
	}
	if q.Class != "" {
		w.Class = &q.Class
	}
	if len(q.Queues) > 0 {
		w.Queues = &q.Queues
	}
	a, err := c.ask(ctx, w)
	return a.Queue, a.More, err
}

// Show gives the case numbered n in full.
func (c *Client) Show(ctx context.Context, n cases.TicketNumber) (CaseView, error) {
	a, err := c.ask(ctx, wireRequest{Op: new(OpShow), Ticket: &n})
	if err != nil {
		return CaseView{}, err
	}
	return *a.Case, nil
}

// Approve puts back the events held for the case numbered n, and decides it.
func (c *Client) Approve(ctx context.Context, n cases.TicketNumber) error {
	_, err := c.ask(ctx, wireRequest{Op: new(OpApprove), Ticket: &n})
	return err
}

// Reject refuses the events held for the case numbered n, for why, a reason id, and decides it.
func (c *Client) Reject(ctx context.Context, n cases.TicketNumber, why string) error {
	_, err := c.ask(ctx, wireRequest{Op: new(OpReject), Ticket: &n, Why: given(why)})
	return err
}

// Takedown takes down what the case numbered n is about, for why, a reason id, and bans its author's key too when
// banAuthor says so; and decides the case.
func (c *Client) Takedown(ctx context.Context, n cases.TicketNumber, why string, banAuthor bool) error {
	w := wireRequest{Op: new(OpTakedown), Ticket: &n, Why: given(why)}
	if banAuthor {
		w.BanAuthor = &banAuthor
	}
	_, err := c.ask(ctx, w)
	return err
}

// Ban bans ban's value for the case numbered n, for why, a reason id.
func (c *Client) Ban(ctx context.Context, n cases.TicketNumber, why string, ban Ban) error {
	_, err := c.ask(ctx, wireRequest{Op: new(OpBan), Ticket: &n, Why: given(why),
		Ban: &wireBan{Type: &ban.Type, Value: &ban.Value}})
	return err
}

// Vanish carries out request, a request to vanish (NIP-62), and gives the ticket number of its case.
func (c *Client) Vanish(ctx context.Context, request nostr.Event) (cases.TicketNumber, error) {
	a, err := c.ask(ctx, wireRequest{Op: new(OpVanish), Request: &request})
	if err != nil {
		return cases.TicketNumber{}, err
	}
	return *a.Ticket, nil
}

// Ticket makes change to the case numbered n: moves it to change.To, or, when that's empty, refers it to the staff
// queue change.Queue.
func (c *Client) Ticket(ctx context.Context, n cases.TicketNumber, change Change) error {
	w := wireRequest{Op: new(OpTicket), Ticket: &n}
	if change.To != "" {
		w.To = &change.To
	} else {
		w.Queue = &change.Queue
	}
	_, err := c.ask(ctx, w)
	return err
}

// Evidence gives the piece of the case numbered n's evidence that ref references.
func (c *Client) Evidence(ctx context.Context, n cases.TicketNumber, ref cases.SealedRef) (Evidence, error) {
	a, err := c.ask(ctx, wireRequest{Op: new(OpEvidence), Ticket: &n, Ref: given(ref)})
	if err != nil {
		return Evidence{}, err
	}
	return *a.Evidence, nil
}

// given is text for a request to give, or nil, for a request that leaves it out, when it's empty.
func given[Text ~string](text Text) *Text {
	if text == "" {
		return nil
	}
	return &text
}

// ask sends the request w gives, as the member signs it, and reads its answer: one that's done, with what its op
// gives back; or the request's refusals, the worker's Refusal, the signer's error, ctx's, or the problem that stops
// the client.
func (c *Client) ask(ctx context.Context, w wireRequest) (answer, error) {
	c.lock.Lock()
	defer c.lock.Unlock()
	if c.stopped != nil {
		return answer{}, c.stopped
	}
	if err := ctx.Err(); err != nil {
		return answer{}, err
	}
	w.V = new(Version)
	request, err := json.Marshal(w)
	if err != nil {
		return answer{}, err
	}
	if len(request) > MostRequest {
		return answer{}, strict.Errors{{Path: "$.content", Problem: TooLong}}
	}
	if _, err := parseRequest(request); err != nil {
		return answer{}, err
	}
	line, err := signRequest(ctx, c.signer, request, c.now())
	if err != nil {
		return answer{}, err
	}
	if _, err := c.out.Write(append(line, '\n')); err != nil {
		c.stopped = fmt.Errorf("%w: %w", NoAnswer, err)
		return answer{}, c.stopped
	}
	a, err := c.read(w)
	if err != nil {
		c.stopped = err
		return answer{}, err
	}
	if !a.OK {
		return answer{}, Refusal(a.Error)
	}
	return a, nil
}

// read reads the answer to the request w gives: one line, at most MostAnswer bytes before its newline, that's an
// answer the protocol gives to w. It reads no further than just past an answer too long.
func (c *Client) read(w wireRequest) (answer, error) {
	var line []byte
	for {
		chunk, err := c.answers.ReadSlice('\n')
		if len(line)+len(chunk) > MostAnswer+len("\n") {
			return answer{}, AnswerTooLong
		}
		line = append(line, chunk...)
		switch {
		case errors.Is(err, bufio.ErrBufferFull):
			continue
		case errors.Is(err, io.EOF):
			return answer{}, NoAnswer
		case err != nil:
			return answer{}, fmt.Errorf("%w: %w", NoAnswer, err)
		}
		var a answer
		if err := strict.Decode(line[:len(line)-1], &a); err != nil || !a.fits(w) {
			return answer{}, NotAnAnswer
		}
		return a, nil
	}
}

// fits reports whether a is an answer the protocol gives to the request w gives: of its version, and refused, in
// words, with nothing else, or done, with what w's op gives back and nothing else: a queue no longer than MostQueued,
// with more only once it's that long; the case w asks for by its ticket; a vanishing's ticket; or the evidence w asks
// for by its reference.
func (a answer) fits(w wireRequest) bool {
	if a.V != Version || a.OK != (a.Error == "") {
		return false
	}
	if a.OK {
		switch *w.Op {
		case OpQueue:
			if len(a.Queue) > MostQueued || a.More && len(a.Queue) < MostQueued {
				return false
			}
			a.Queue, a.More = nil, false
		case OpShow:
			if a.Case == nil || a.Case.Ticket != *w.Ticket {
				return false
			}
			a.Case = nil
		case OpVanish:
			if a.Ticket == nil {
				return false
			}
			a.Ticket = nil
		case OpEvidence:
			if a.Evidence == nil || a.Evidence.Ref != *w.Ref {
				return false
			}
			a.Evidence = nil
		}
	}
	return a.Queue == nil && !a.More && a.Case == nil && a.Ticket == nil && a.Evidence == nil
}
