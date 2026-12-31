package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"strconv"
	"strings"
	"text/tabwriter"
	"time"

	"github.com/noidme-git/NamusKit/relay/staff"
)

// names writes the values that name a person or what they posted: each as a keyed hash, <id:…>, the same for the same
// value within one run and unlinkable to another run's, its key drawn for the run; or, when the member asked to see
// them, as they are, quoted when they hold a character that doesn't print (asShown).
type names struct {
	key []byte // the run's key; nil to write values as they are
}

// newNames draws the run's key from random, or none when reveal asks for the values as they are.
func newNames(random io.Reader, reveal bool) (names, error) {
	if reveal {
		return names{}, nil
	}
	key := make([]byte, sha256.Size)
	if _, err := io.ReadFull(random, key); err != nil {
		return names{}, err
	}
	return names{key: key}, nil
}

// of is value as the run writes it.
func (n names) of(value string) string {
	if n.key == nil {
		return asShown(value)
	}
	mac := hmac.New(sha256.New, n.key)
	mac.Write([]byte(value))
	return "<id:" + hex.EncodeToString(mac.Sum(nil)[:4]) + ">"
}

// asShown is value as it is; or, when it holds a character that doesn't print, quoted as Go quotes text, every such
// character escaped. A value a report names may hold any text, as an address's d tag may (package nostr), so none of
// it may act on the member's terminal: a control code that retitles the window, returns the cursor or erases the
// line, or a mark that turns the text around, would let it forge what the member reads before deciding a case. Quoted,
// it reads exactly, and Go's strconv.Unquote gives it back.
func asShown(value string) string {
	if strings.ContainsFunc(value, func(r rune) bool { return !strconv.IsGraphic(r) }) {
		return strconv.QuoteToGraphic(value)
	}
	return value
}

// when is a time in seconds since 1970 as RFC 3339 writes it, in UTC.
func when(seconds int64) string {
	return time.Unix(seconds, 0).UTC().Format(time.RFC3339)
}

// queueName is a staff queue's name, or "(general)" for the general queue: no staff queue's name, as the case journal
// takes one, holds a parenthesis.
func queueName(queue string) string {
	if queue == "" {
		return "(general)"
	}
	return queue
}

// orDash is text, or "-" for none.
func orDash(text string) string {
	if text == "" {
		return "-"
	}
	return text
}

// writeQueue writes the queue to stdout, a case a line under a line of headings, each by its ticket number and its
// subject's type alone, as the worker gives it; and says when there are more cases than it gives.
func writeQueue(stdout io.Writer, queued []staff.Queued, more bool) error {
	if len(queued) == 0 {
		return said(stdout, "no case awaits a decision")
	}
	table := tabwriter.NewWriter(stdout, 0, 0, 2, ' ', 0)
	fmt.Fprintln(table, "ticket\tstate\tkind\tsubject\treason\tclass\tqueue\topened\tdue")
	for _, q := range queued {
		due := "-"
		if q.Promise != "" {
			due = string(q.Promise) + " " + when(q.Due)
		}
		fmt.Fprintf(table, "%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", q.Ticket, q.State, q.Kind, orDash(string(q.Subject)),
			orDash(q.Reason), orDash(q.Class), queueName(q.Queue), when(q.Opened), due)
	}
	if err := table.Flush(); err != nil {
		return err
	}
	if more {
		return said(stdout, "more cases await a decision than these %d: ask for fewer, by state, class or queue",
			len(queued))
	}
	return nil
}

// writeCase writes one case in full to stdout, a line for each thing it gives, under its label: its values, as ids
// writes them.
func writeCase(stdout io.Writer, view staff.CaseView, ids names) error {
	var text strings.Builder
	line := func(label, value string) { fmt.Fprintf(&text, "%-9s %s\n", label, value) }
	line("ticket", view.Ticket.String())
	line("kind", string(view.Kind))
	if view.Subject != (staff.Subject{}) {
		line("subject", string(view.Subject.Type)+" "+ids.of(view.Subject.Value))
	}
	if view.Reason != "" {
		line("reason", view.Reason)
	}
	if view.Class != "" {
		line("class", view.Class)
	}
	line("queue", queueName(view.Queue))
	if view.Reporter {
		line("reporter", "reachable")
	} else {
		line("reporter", "not reachable")
	}
	if view.Due.Acknowledge != 0 {
		line("due", "acknowledge by "+when(view.Due.Acknowledge))
	}
	if view.Due.Resolve != 0 {
		line("due", "resolve by "+when(view.Due.Resolve))
	}
	for _, step := range view.Trail {
		line("trail", string(step.State)+" at "+when(step.At))
	}
	for _, ref := range view.Evidence {
		line("evidence", string(ref))
	}
	for _, owner := range view.Traces.Owners {
		line("owner", ids.of(owner))
	}
	for _, device := range view.Traces.Devices {
		line("device", ids.of(device))
	}
	for _, blob := range view.Traces.Blobs {
		line("blob", ids.of(blob))
	}
	if view.Shredded != 0 {
		line("shredded", when(view.Shredded))
	}
	for _, r := range view.Runs {
		line("run", fmt.Sprintf("%d for %s: %s", r.Number, r.Why, runSteps(r.Steps)))
	}
	_, err := io.WriteString(stdout, text.String())
	return err
}

// runSteps are a run's steps, each its kind and its times, in order.
func runSteps(steps []staff.RunStep) string {
	parts := make([]string, len(steps))
	for index, step := range steps {
		var times []string
		if step.Started != 0 {
			times = append(times, "started "+when(step.Started))
		}
		if step.Done != 0 {
			times = append(times, "done "+when(step.Done))
		}
		if step.Failed != 0 {
			times = append(times, "failed "+when(step.Failed))
		}
		if len(times) == 0 {
			times = append(times, "not started")
		}
		parts[index] = string(step.Kind) + " " + strings.Join(times, ", ")
	}
	return strings.Join(parts, "; ")
}
