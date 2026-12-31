package main

import (
	"context"
	"flag"
	"fmt"
	"io"
	"os"
	"strings"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/staff"
)

// order is a command read whole from its command line: given the configuration, a client of the session with the
// worker, and standard output, it asks the worker for what the command does, and says what was done.
type order func(ctx context.Context, c modctlConfig, client *staff.Client, stdout io.Writer, w world) error

// parse reads the command args name, first, then its flags and arguments, and gives its name and its order; or the
// usage error that says what's wrong with it. It reads no file: the order does, once the command line is whole.
func parse(args []string) (string, order, error) {
	name, rest := args[0], args[1:]
	var o order
	var err error
	switch name {
	case "queue":
		o, err = parseQueue(rest)
	case "show":
		o, err = parseShow(rest)
	case "approve":
		o, err = parseApprove(rest)
	case "reject":
		o, err = parseReject(rest)
	case "takedown":
		o, err = parseTakedown(rest)
	case "ban":
		o, err = parseBan(rest)
	case "vanish":
		o, err = parseVanish(rest)
	case "ticket":
		o, err = parseTicket(rest)
	case "evidence":
		name = "evidence open"
		o, err = parseEvidence(rest)
	default:
		return "", nil, errUsage("an unknown command")
	}
	return name, o, err
}

// arguments reads a command's flags from args, as define defines them, and gives the arguments after them. A flag
// the command doesn't take is a usage error.
func arguments(name string, args []string, define func(*flag.FlagSet)) ([]string, error) {
	set := flag.NewFlagSet(name, flag.ContinueOnError)
	set.SetOutput(io.Discard)
	if define != nil {
		define(set)
	}
	if err := set.Parse(args); err != nil {
		return nil, errUsage(name + ": " + err.Error())
	}
	return set.Args(), nil
}

// ticketAnd reads a command's flags from args, as define defines them, then its ticket number, as a person may type
// it, then at most most arguments more, which it gives.
func ticketAnd(name string, args []string, define func(*flag.FlagSet), most int) (cases.TicketNumber, []string,
	error) {
	rest, err := arguments(name, args, define)
	switch {
	case err != nil:
		return cases.TicketNumber{}, nil, err
	case len(rest) == 0:
		return cases.TicketNumber{}, nil, errUsage(name + ": a ticket number is required")
	case len(rest) > 1+most:
		return cases.TicketNumber{}, nil, errUsage(name + ": an argument too many")
	}
	n, err := cases.ParseTicketNumber(rest[0])
	if err != nil {
		return cases.TicketNumber{}, nil, errUsage(name + ": " + err.Error())
	}
	return n, rest[1:], nil
}

// reason is the reason the arguments after a command's others give, or "" for none, which the protocol refuses for
// each order that needs one, in its own words.
func reason(rest []string) string {
	if len(rest) == 0 {
		return ""
	}
	return rest[0]
}

// said writes one line of what was done to stdout.
func said(stdout io.Writer, format string, values ...any) error {
	_, err := fmt.Fprintf(stdout, format+"\n", values...)
	return err
}

// texts is a flag the command line may give more than once, each time one text more.
type texts []string

// String gives the texts the flag was given, as package flag prints them.
func (t *texts) String() string { return strings.Join(*t, ",") }

// Set takes one text more.
func (t *texts) Set(text string) error {
	*t = append(*t, text)
	return nil
}

// optionalText is a flag's text, and whether the command line gave the flag, "" included.
type optionalText struct {
	text    string
	isGiven bool
}

// String gives the flag's text, as package flag prints it.
func (o *optionalText) String() string { return o.text }

// Set takes the flag's text, and that the command line gave it.
func (o *optionalText) Set(text string) error {
	o.text, o.isGiven = text, true
	return nil
}

// parseQueue reads queue: the cases awaiting a decision, in the state, the clock class and the staff queues it's
// given, each when it's given.
func parseQueue(args []string) (order, error) {
	var state, class string
	var queues texts
	rest, err := arguments("queue", args, func(set *flag.FlagSet) {
		set.StringVar(&state, "state", "", "where the cases stand: received, acknowledged, held or reviewing")
		set.StringVar(&class, "class", "", "the clock class the cases run on")
		set.Var(&queues, "queue", `a staff queue the cases may be in, "" for the general queue; once for each`)
	})
	switch {
	case err != nil:
		return nil, err
	case len(rest) > 0:
		return nil, errUsage("queue: an argument too many")
	}
	q := staff.Query{State: cases.State(state), Class: class, Queues: queues}
	return func(ctx context.Context, _ modctlConfig, client *staff.Client, stdout io.Writer, _ world) error {
		queued, more, err := client.Queue(ctx, q)
		if err != nil {
			return err
		}
		return writeQueue(stdout, queued, more)
	}, nil
}

// parseShow reads show: one case in full, its values hashed unless -show asks to see them.
func parseShow(args []string) (order, error) {
	var reveal bool
	n, _, err := ticketAnd("show", args, func(set *flag.FlagSet) {
		set.BoolVar(&reveal, "show", false, "show the case's values as they are, not hashed")
	}, 0)
	if err != nil {
		return nil, err
	}
	return func(ctx context.Context, _ modctlConfig, client *staff.Client, stdout io.Writer, w world) error {
		view, err := client.Show(ctx, n)
		if err != nil {
			return err
		}
		ids, err := newNames(w.random, reveal)
		if err != nil {
			return err
		}
		return writeCase(stdout, view, ids)
	}, nil
}

// parseApprove reads approve: the events held for a case put back.
func parseApprove(args []string) (order, error) {
	n, _, err := ticketAnd("approve", args, nil, 0)
	if err != nil {
		return nil, err
	}
	return func(ctx context.Context, _ modctlConfig, client *staff.Client, stdout io.Writer, _ world) error {
		if err := client.Approve(ctx, n); err != nil {
			return err
		}
		return said(stdout, "%s: approved", n)
	}, nil
}

// parseReject reads reject: the events held for a case refused, for a reason.
func parseReject(args []string) (order, error) {
	n, rest, err := ticketAnd("reject", args, nil, 1)
	if err != nil {
		return nil, err
	}
	why := reason(rest)
	return func(ctx context.Context, _ modctlConfig, client *staff.Client, stdout io.Writer, _ world) error {
		if err := client.Reject(ctx, n, why); err != nil {
			return err
		}
		return said(stdout, "%s: rejected for %s", n, why)
	}, nil
}

// parseTakedown reads takedown: what a case is about taken down, for a reason, and its author's key banned too with
// -ban-author.
func parseTakedown(args []string) (order, error) {
	var banAuthor bool
	n, rest, err := ticketAnd("takedown", args, func(set *flag.FlagSet) {
		set.BoolVar(&banAuthor, "ban-author", false, "ban the author's key too")
	}, 1)
	if err != nil {
		return nil, err
	}
	why := reason(rest)
	return func(ctx context.Context, _ modctlConfig, client *staff.Client, stdout io.Writer, _ world) error {
		if err := client.Takedown(ctx, n, why, banAuthor); err != nil {
			return err
		}
		if banAuthor {
			return said(stdout, "%s: taken down for %s, and its author's key banned", n, why)
		}
		return said(stdout, "%s: taken down for %s", n, why)
	}, nil
}

// parseBan reads ban: one value banned for a case, by its type, for a reason.
func parseBan(args []string) (order, error) {
	rest, err := arguments("ban", args, nil)
	switch {
	case err != nil:
		return nil, err
	case len(rest) < 3:
		return nil, errUsage("ban: a ticket number, a type and a value are required, then a reason")
	case len(rest) > 4:
		return nil, errUsage("ban: an argument too many")
	}
	n, err := cases.ParseTicketNumber(rest[0])
	if err != nil {
		return nil, errUsage("ban: " + err.Error())
	}
	ban, why := staff.Ban{Type: bans.Subject(rest[1]), Value: rest[2]}, reason(rest[3:])
	return func(ctx context.Context, _ modctlConfig, client *staff.Client, stdout io.Writer, _ world) error {
		if err := client.Ban(ctx, n, why, ban); err != nil {
			return err
		}
		return said(stdout, "%s: the %s banned for %s", n, ban.Type, why)
	}, nil
}

// parseVanish reads vanish: a request to vanish carried out, the signed event a file holds.
func parseVanish(args []string) (order, error) {
	rest, err := arguments("vanish", args, nil)
	switch {
	case err != nil:
		return nil, err
	case len(rest) == 0:
		return nil, errUsage("vanish: the file of the request is required")
	case len(rest) > 1:
		return nil, errUsage("vanish: an argument too many")
	}
	file := rest[0]
	return func(ctx context.Context, _ modctlConfig, client *staff.Client, stdout io.Writer, _ world) error {
		data, err := os.ReadFile(file)
		if err != nil {
			return err
		}
		request, err := nostr.ParseEvent(data)
		if err != nil {
			return fmt.Errorf("%s: %w", file, err)
		}
		n, err := client.Vanish(ctx, request)
		if err != nil {
			return err
		}
		return said(stdout, "%s: the request to vanish is carried out", n)
	}, nil
}

// parseTicket reads ticket: one change to a case, a move to the state -to gives, or a referral to the staff queue
// -queue gives, "" for the general queue.
func parseTicket(args []string) (order, error) {
	var to string
	var queue optionalText
	n, _, err := ticketAnd("ticket", args, func(set *flag.FlagSet) {
		set.StringVar(&to, "to", "", "the state the case moves to: acknowledged, reviewing, decided or closed")
		set.Var(&queue, "queue", `the staff queue the case is referred to, "" for the general queue`)
	}, 0)
	switch {
	case err != nil:
		return nil, err
	case (to != "") == queue.isGiven:
		return nil, errUsage("ticket: -to or -queue, one of them, is required")
	}
	change := staff.Change{To: cases.State(to), Queue: queue.text}
	return func(ctx context.Context, _ modctlConfig, client *staff.Client, stdout io.Writer, _ world) error {
		if err := client.Ticket(ctx, n, change); err != nil {
			return err
		}
		switch {
		case change.To != "":
			return said(stdout, "%s: moved to %s", n, change.To)
		case change.Queue == "":
			return said(stdout, "%s: referred to the general queue", n)
		}
		return said(stdout, "%s: referred to %s", n, change.Queue)
	}, nil
}
