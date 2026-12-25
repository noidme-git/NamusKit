package staff

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Version is the version of the protocol: the "v" every request and answer gives.
const Version = 1

// MostRequest is the longest a request may be, in bytes, as its event's content gives it: 64 KiB, room for a request
// to vanish with a long note.
const MostRequest = 64 << 10

// MostAnswer is the longest an answer may be, in bytes, before its newline: 16 MiB, room for a piece of evidence of
// some 12 MiB, whose bytes JSON writes in base64. Serve refuses a request whose answer would be longer with
// AnswerTooLong, and a Client reads no answer longer.
const MostAnswer = 16 << 20

// MostQueued is the most cases an answer to queue gives: the soonest due, and "more" when there are more.
const MostQueued = 1000

// Op is what a request asks for.
type Op string

// The ops a request asks for.
const (
	// OpQueue asks for the cases awaiting a decision.
	OpQueue Op = "queue"
	// OpShow asks for one case in full.
	OpShow Op = "show"
	// OpApprove puts back the events held for a case.
	OpApprove Op = "approve"
	// OpReject refuses the events held for a case, for a reason.
	OpReject Op = "reject"
	// OpTakedown takes down what a case is about.
	OpTakedown Op = "takedown"
	// OpBan bans one value for a case.
	OpBan Op = "ban"
	// OpVanish carries out a request to vanish.
	OpVanish Op = "vanish"
	// OpTicket changes a case: the state it stands in, or the staff queue it's in.
	OpTicket Op = "ticket"
	// OpEvidence reads one piece of a case's evidence.
	OpEvidence Op = "evidence"
)

// The problems a request is refused with, beside strict's and cases', and Failed. Each says what's wrong, never with
// what.
const (
	// UnsupportedVersion is a request whose "v" isn't Version.
	UnsupportedVersion strict.Problem = `not a version the staff channel takes: "v" is 1`
	// UnknownOp is a request for an op the protocol doesn't have.
	UnknownOp strict.Problem = "not an op the staff channel takes"
	// NotForThisOp is a value a request gives that its op doesn't take, such as a ticket in a queue's request.
	NotForThisOp strict.Problem = "a value this op doesn't take"
	// NoValue is a value a request's op needs that the request doesn't give.
	NoValue strict.Problem = "no value: this op needs it"
	// TooLong is a line longer than MostLine, or a request longer than MostRequest.
	TooLong strict.Problem = "longer than a request may be"
	// AnswerTooLong is a request whose answer would be longer than MostAnswer.
	AnswerTooLong strict.Problem = "longer than an answer may be"
	// NotAReason is a why that isn't a reason id: 1 to 64 bytes of lowercase letters, digits, "." and "-", as the
	// ban list writes one (package bans).
	NotAReason strict.Problem = "not a reason id: 1 to 64 bytes of lowercase letters, digits, . and -"
	// NotABan is a ban's type a member of staff doesn't give: the worker's own plans write vanished and held.
	NotABan strict.Problem = "not a ban staff give: key, network, address, event, hash or device"
	// NotAMove is a state staff don't move a case to: a hold's plan moves it to held, and nothing moves it back to
	// received.
	NotAMove strict.Problem = "not a state staff move a case to: acknowledged, reviewing, decided or closed"
	// NotAwaiting is a queue's state that isn't one of a case awaiting a decision.
	NotAwaiting strict.Problem = "not a state of a case awaiting a decision: received, acknowledged, held or reviewing"
	// OneChange is a ticket's request that gives no change, or both: a state to move to, and a staff queue.
	OneChange strict.Problem = `one change: "to", a state to move the case to, or "queue", a staff queue`
	// Failed is a desk that couldn't do what a request asked, for a reason it keeps to itself, which the worker's
	// own log and counts say.
	Failed strict.Problem = "the worker couldn't do it"
)

// Desk carries out the orders a session gives, for the member of staff by the session is for, as the operator's
// stores name a member: "staff:" and their identity. Each method returns once its order is carried out, or with the
// error that stopped it: a strict.Problem or a strict.Errors, whose words the answer gives, or any other error, which
// it gives as Failed. Several sessions may use one desk at once.
type Desk interface {
	// Queue gives the cases q matches that await a decision, the soonest due first.
	Queue(ctx context.Context, by string, q Query) ([]Queued, error)
	// Show gives the case numbered n in full.
	Show(ctx context.Context, by string, n cases.TicketNumber) (CaseView, error)
	// Approve puts back, as their authors signed them, the events held for the case numbered n, and decides it.
	Approve(ctx context.Context, by string, n cases.TicketNumber) error
	// Reject refuses the events held for the case numbered n, for why, a reason id, and decides it.
	Reject(ctx context.Context, by string, n cases.TicketNumber, why string) error
	// Takedown takes down what the case numbered n is about, for why, a reason id, and bans its author's key too when
	// banAuthor says so; and decides the case.
	Takedown(ctx context.Context, by string, n cases.TicketNumber, why string, banAuthor bool) error
	// Ban bans ban's value for the case numbered n, for why, a reason id.
	Ban(ctx context.Context, by string, n cases.TicketNumber, why string, ban Ban) error
	// Vanish carries out request, a request to vanish (NIP-62), and gives the ticket number of its case.
	Vanish(ctx context.Context, by string, request nostr.Event) (cases.TicketNumber, error)
	// Ticket makes change to the case numbered n.
	Ticket(ctx context.Context, by string, n cases.TicketNumber, change Change) error
	// Evidence gives the piece of the case numbered n's evidence that ref references.
	Evidence(ctx context.Context, by string, n cases.TicketNumber, ref cases.SealedRef) (Evidence, error)
}

// Query asks for the cases awaiting a decision that match every field it gives; the zero Query asks for every one.
type Query struct {
	// State is where the cases stand: received, acknowledged, held or reviewing; empty for any.
	State cases.State
	// Class is the clock class the cases run on; empty for any.
	Class string
	// Queues are the staff queues the cases may be in, "" for the general queue; none for every queue.
	Queues []string
}

// Queued is a case in the queue, as an answer gives it: by its ticket number, and never what it's about, but its
// type. Times are seconds since 1970.
type Queued struct {
	// Ticket is the case's ticket number.
	Ticket cases.TicketNumber `json:"ticket"`
	// Kind is what the case is.
	Kind cases.Kind `json:"kind"`
	// State is where it stands.
	State cases.State `json:"state"`
	// Subject is the type of what it's about; empty for a case about nothing one value names.
	Subject cases.SubjectType `json:"subject,omitempty"`
	// Reason is the reason it was opened for; empty for none.
	Reason string `json:"reason,omitempty"`
	// Class is the clock class it runs on; empty for none.
	Class string `json:"class,omitempty"`
	// Opened is when it opened.
	Opened int64 `json:"opened"`
	// Promise is the promise that places it in the queue, the soonest due of those not kept; empty for none.
	Promise cases.Promise `json:"promise,omitempty"`
	// Due is when that promise runs out; zero for none.
	Due int64 `json:"due,omitempty"`
	// Queue is the staff queue it's in; empty for the general queue.
	Queue string `json:"queue,omitempty"`
}

// CaseView is one case in full, as show gives it. It never holds the case's raw ID, which is never shown, nor how to
// reach its reporter: only whether it has a way. Times are seconds since 1970, zero for none.
type CaseView struct {
	// Ticket is the case's ticket number.
	Ticket cases.TicketNumber `json:"ticket"`
	// Kind is what the case is.
	Kind cases.Kind `json:"kind"`
	// Subject is what it's about; zero for nothing one value names.
	Subject Subject `json:"subject,omitzero"`
	// Reason is the reason it was opened for; empty for none.
	Reason string `json:"reason,omitempty"`
	// Class is the clock class it runs on; empty for none.
	Class string `json:"class,omitempty"`
	// Reporter says it has a way to reach its reporter.
	Reporter bool `json:"reporter,omitempty"`
	// Evidence are the references, in the sealed store, of what it was given to show its point.
	Evidence []cases.SealedRef `json:"evidence,omitempty"`
	// Due is when its clock says it must be acknowledged and resolved.
	Due Due `json:"due,omitzero"`
	// Trail is every state it has been in, the earliest first.
	Trail []TrailStep `json:"trail"`
	// Traces are what its subject is known by beyond its own value.
	Traces Traces `json:"traces,omitzero"`
	// Shredded is when its material in the sealed store was shredded.
	Shredded int64 `json:"shredded,omitempty"`
	// Queue is the staff queue it's in; empty for the general queue.
	Queue string `json:"queue,omitempty"`
	// Runs are the plans run for it, the first first, with when each step started, and was done or failed.
	Runs []Run `json:"runs,omitempty"`
}

// Subject is what a case is about: its type, and the one value of that type it names.
type Subject struct {
	// Type is the subject's type.
	Type cases.SubjectType `json:"type"`
	// Value is its value.
	Value string `json:"value"`
}

// Due is when a case's clock says it must be acknowledged and resolved, in seconds since 1970; zero for a promise
// its clock doesn't make.
type Due struct {
	// Acknowledge is when it must be acknowledged.
	Acknowledge int64 `json:"acknowledge,omitempty"`
	// Resolve is when it must be resolved.
	Resolve int64 `json:"resolve,omitempty"`
}

// TrailStep is a state a case has been in, and when it moved there, in seconds since 1970.
type TrailStep struct {
	// State is the state.
	State cases.State `json:"state"`
	// At is when it moved there.
	At int64 `json:"at"`
}

// Traces are what a case's subject is known by beyond its own value: the keys that own it, the devices it came from,
// as keyed hashes, and the blobs it holds, by SHA-256.
type Traces struct {
	// Owners are the public keys of the subject's authors.
	Owners []string `json:"owners,omitempty"`
	// Devices are the devices it came from, each as the ban list's keyed hash names it.
	Devices []string `json:"devices,omitempty"`
	// Blobs are the SHA-256 of the blobs it holds.
	Blobs []string `json:"blobs,omitempty"`
}

// Run is a plan run for a case: its number in the worker's record, its reason, and its steps' times.
type Run struct {
	// Number is the run's number.
	Number int `json:"number"`
	// Why is the plan's reason.
	Why string `json:"why"`
	// Steps are the plan's steps, in order.
	Steps []RunStep `json:"steps"`
}

// RunStep is one step of a run: its kind, and when it started, and was done or failed for good, in seconds since
// 1970; zero until it does.
type RunStep struct {
	// Kind is what the step does.
	Kind plans.Kind `json:"kind"`
	// Started is when it started.
	Started int64 `json:"started,omitempty"`
	// Done is when it was done.
	Done int64 `json:"done,omitempty"`
	// Failed is when it failed for good.
	Failed int64 `json:"failed,omitempty"`
}

// Ban is one value a member of staff bans: its type, one a member gives (key, network, address, event, hash or
// device), and its value, written as the ban list writes it (package bans).
type Ban struct {
	// Type is what the ban names.
	Type bans.Subject `json:"type"`
	// Value is the one value of Type it names.
	Value string `json:"value"`
}

// Change is what a ticket's request changes: the state the case moves to, or, when To is empty, the staff queue it's
// referred to.
type Change struct {
	// To is the state the case moves to: acknowledged, reviewing, decided or closed; empty for a referral.
	To cases.State
	// Queue is the staff queue the case is referred to, when To is empty: "" for the general queue.
	Queue string
}

// Evidence is one piece of a case's evidence, as the sealed store gives it: an Online object's material, which the
// worker opens, or an Offline object sealed to the evidence key, with its kind and when it was put, for the holder of
// the key's private half to open.
type Evidence struct {
	// Ref is its reference.
	Ref cases.SealedRef `json:"ref"`
	// Kind is an Offline object's kind; empty for an Online one.
	Kind string `json:"kind,omitempty"`
	// At is when an Offline object was put, in seconds since 1970; zero for an Online one.
	At int64 `json:"at,omitempty"`
	// Material is an Online object's bytes.
	Material []byte `json:"material,omitempty"`
	// Sealed is an Offline object's sealed bytes.
	Sealed []byte `json:"sealed,omitempty"`
}

// answer is an answer as its line gives it, and as a client reads one.
type answer struct {
	V        int                 `json:"v"`
	OK       bool                `json:"ok"`
	Error    string              `json:"error,omitempty"`
	Queue    []Queued            `json:"queue,omitempty"`
	More     bool                `json:"more,omitempty"`
	Case     *CaseView           `json:"case,omitempty"`
	Ticket   *cases.TicketNumber `json:"ticket,omitempty"`
	Evidence *Evidence           `json:"evidence,omitempty"`
}

// Serve runs a session for member: it reads the requests in gives, one a line, each signed by the member's key, and
// writes each one's answer to out, one a line, in order, giving each request the protocol takes to desk, for the
// member as the stores name them. now is the worker's time, which a request's must be within Window of. A blank line
// it passes over; the last line may end with the stream, without its newline. It returns nil once in ends, the error
// of an answer it can't write or of a stream it can't read, and ctx's error once ctx ends, answering nothing more.
func Serve(ctx context.Context, in io.Reader, out io.Writer, member Member, now func() time.Time, desk Desk) error {
	lines := bufio.NewReaderSize(in, MostLine+1)
	for {
		if err := ctx.Err(); err != nil {
			return err
		}
		line, err := readLine(lines)
		if errors.Is(err, io.EOF) {
			return nil
		}
		var a answer
		switch {
		case errors.Is(err, TooLong):
			a = answer{V: Version, Error: string(TooLong)}
		case err != nil:
			return err
		case len(bytes.TrimSpace(line)) == 0:
			continue
		default:
			a = respond(ctx, line, member, now(), desk)
		}
		if err := ctx.Err(); err != nil {
			return err
		}
		data, err := json.Marshal(a)
		if err != nil {
			data, _ = json.Marshal(answer{V: Version, Error: string(Failed)})
		}
		if len(data) > MostAnswer {
			data, _ = json.Marshal(answer{V: Version, Error: string(AnswerTooLong)})
		}
		if _, err := out.Write(append(data, '\n')); err != nil {
			return err
		}
	}
}

// Refuse writes to out the one answer that refuses a whole session, before its first request, in err's words as Serve
// gives a desk's refusal: for a transport that checks what opens a session, such as the line a worker's bridge opens
// one with, naming its member. It returns the error of an answer it can't write.
func Refuse(out io.Writer, err error) error {
	data, marshalErr := json.Marshal(failed(err))
	if marshalErr != nil {
		data, _ = json.Marshal(answer{V: Version, Error: string(Failed)})
	}
	_, err = out.Write(append(data, '\n'))
	return err
}

// readLine reads one line from lines, a reader whose buffer holds MostLine bytes and a newline, and returns it without
// its newline, or a line the stream ends without one: TooLong, having read past it, for a line longer than MostLine;
// and io.EOF once the stream has ended.
func readLine(lines *bufio.Reader) ([]byte, error) {
	isTooLong := false
	for {
		chunk, err := lines.ReadSlice('\n')
		if errors.Is(err, bufio.ErrBufferFull) {
			isTooLong = true
			continue
		}
		if err != nil && (!errors.Is(err, io.EOF) || len(chunk) == 0 && !isTooLong) {
			return nil, err
		}
		line := bytes.TrimSuffix(chunk, []byte("\n"))
		if isTooLong || len(line) > MostLine {
			return nil, TooLong
		}
		return line, nil
	}
}

// respond reads line as a request member signed, at now, and answers it: once it's read whole and passes the
// protocol's rules, with what desk gives back for it, on ctx.
func respond(ctx context.Context, line []byte, member Member, now time.Time, desk Desk) answer {
	request, err := openRequest(line, member.Key, now)
	if err != nil {
		return answer{V: Version, Error: err.Error()}
	}
	r, err := parseRequest(request)
	if err != nil {
		return answer{V: Version, Error: err.Error()}
	}
	by := member.By
	switch r.op {
	case OpQueue:
		queue, err := desk.Queue(ctx, by, r.query)
		if err != nil {
			return failed(err)
		}
		a := answer{V: Version, OK: true, Queue: queue}
		if len(queue) > MostQueued {
			a.Queue, a.More = queue[:MostQueued], true
		}
		return a
	case OpShow:
		view, err := desk.Show(ctx, by, r.ticket)
		if err != nil {
			return failed(err)
		}
		return answer{V: Version, OK: true, Case: &view}
	case OpVanish:
		ticket, err := desk.Vanish(ctx, by, r.request)
		if err != nil {
			return failed(err)
		}
		return answer{V: Version, OK: true, Ticket: &ticket}
	case OpEvidence:
		evidence, err := desk.Evidence(ctx, by, r.ticket, r.ref)
		if err != nil {
			return failed(err)
		}
		return answer{V: Version, OK: true, Evidence: &evidence}
	}
	return done(order(ctx, r, by, desk))
}

// order gives desk r, an order that gives nothing back but whether it's done.
func order(ctx context.Context, r request, by string, desk Desk) error {
	switch r.op {
	case OpApprove:
		return desk.Approve(ctx, by, r.ticket)
	case OpReject:
		return desk.Reject(ctx, by, r.ticket, r.why)
	case OpTakedown:
		return desk.Takedown(ctx, by, r.ticket, r.why, r.banAuthor)
	case OpBan:
		return desk.Ban(ctx, by, r.ticket, r.why, r.ban)
	}
	return desk.Ticket(ctx, by, r.ticket, r.change)
}

// done is the answer to an order the desk carried out, or didn't.
func done(err error) answer {
	if err != nil {
		return failed(err)
	}
	return answer{V: Version, OK: true}
}

// failed is the answer to a request the desk didn't do: its refusals, as a strict.Errors gives them; the problem it
// gave, when it gave one; or Failed.
func failed(err error) answer {
	if refusals, isRefusals := errors.AsType[strict.Errors](err); isRefusals && len(refusals) > 0 {
		return answer{V: Version, Error: refusals.Error()}
	}
	if problem, isProblem := errors.AsType[strict.Problem](err); isProblem && problem != "" {
		return answer{V: Version, Error: string(problem)}
	}
	return answer{V: Version, Error: string(Failed)}
}
