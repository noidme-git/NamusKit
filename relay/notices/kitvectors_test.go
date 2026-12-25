package notices_test

import (
	"encoding/json"
	"reflect"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/notices"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// updateInput is a ticket's update as the kit's coding is given it: the operator's key that writes it and the
// reporter's it goes to, the text the reporter reads, the ticket and its state, the update's date, and its due date,
// record digest and decision when it has them. Times are seconds since 1970.
type updateInput struct {
	Author    string          `json:"author"`
	Date      int64           `json:"date"`
	Decision  *updateDecision `json:"decision"`
	Digest    *string         `json:"digest"`
	Due       *int64          `json:"due"`
	Recipient string          `json:"recipient"`
	State     string          `json:"state"`
	Text      string          `json:"text"`
	Ticket    string          `json:"ticket"`
}

// updateDecision is a decision an update tells of: its outcome, when it was made, whether no person made it, its
// reasons, and its appeal when it has one.
type updateDecision struct {
	Appeal    *updateAppeal  `json:"appeal"`
	Automated bool           `json:"automated"`
	Decided   int64          `json:"decided"`
	Outcome   string         `json:"outcome"`
	Reasons   []updateReason `json:"reasons"`
}

// updateReason is one of a decision's reasons, with its details when it has some.
type updateReason struct {
	Details *string `json:"details"`
	ID      string  `json:"id"`
	Title   string  `json:"title"`
}

// updateAppeal is where an appeal stands, with its deadline and route when it has them.
type updateAppeal struct {
	Route *string `json:"route"`
	State string  `json:"state"`
	Until *int64  `json:"until"`
}

// updateExpect is the private chat message the kit's coding writes for the update: a rumor, with its ID.
type updateExpect struct {
	Rumor json.RawMessage `json:"rumor"`
}

// orEmpty is the text text points to, or empty for none.
func orEmpty(text *string) string {
	if text == nil {
		return ""
	}
	return *text
}

// orZero is the time seconds points to, or the zero time for none.
func orZero(seconds *int64) time.Time {
	if seconds == nil {
		return time.Time{}
	}
	return time.Unix(*seconds, 0).UTC()
}

// ticketUpdateOf is the update input gives, as a TicketUpdate holds it, failing t when its ticket isn't a number.
func ticketUpdateOf(t *testing.T, input updateInput) notices.TicketUpdate {
	t.Helper()
	number, err := cases.ParseTicketNumber(input.Ticket)
	if err != nil {
		t.Fatalf("its ticket %q: %v", input.Ticket, err)
	}
	update := notices.TicketUpdate{Ticket: number, State: cases.TicketState(input.State),
		Date: time.Unix(input.Date, 0).UTC(), Due: orZero(input.Due), Digest: orEmpty(input.Digest)}
	if d := input.Decision; d != nil {
		decision := &notices.Decision{Outcome: d.Outcome, Decided: time.Unix(d.Decided, 0).UTC(),
			Automated: d.Automated}
		for _, reason := range d.Reasons {
			decision.Reasons = append(decision.Reasons, notices.Reason{ID: reason.ID, Title: reason.Title,
				Details: orEmpty(reason.Details)})
		}
		if a := d.Appeal; a != nil {
			decision.Appeal = &notices.Appeal{State: a.State, Until: orZero(a.Until), Route: orEmpty(a.Route)}
		}
		update.Decision = decision
	}
	return update
}

// A ticket's update is the very message the kit's coding writes: from the operator's key to the reporter's, dated as
// the update, with the reporter's text, and the tags in the kit's order, so a reporter's device reads each update a
// relay sends as the operator meant it, in every state, with every part of a decision and of its appeal. The kit has
// written the area, so a run without it fails.
func TestTicketUpdateVectors(t *testing.T) {
	vectors.Require(t, "ticket-updates").Run(t, func(t *testing.T, c vectors.Case) {
		var input updateInput
		var expect updateExpect
		c.Decode(t, &input, &expect)
		want, err := nostr.ParseRumor(expect.Rumor)
		if err != nil {
			t.Fatalf("its rumor doesn't read as an unsigned event with its own ID: %v", err)
		}
		rumor := ticketUpdateOf(t, input).Rumor(input.Recipient, input.Text)
		if rumor.PubKey != "" || rumor.ID != "" || rumor.Sig != "" {
			t.Fatalf("Rumor gave the key %q, the ID %q and the signature %q; want none, which the mailbox sets",
				rumor.PubKey, rumor.ID, rumor.Sig)
		}
		if !reflect.DeepEqual(rumor.Tags, want.Tags) {
			t.Fatalf("Rumor's tags are %q; the kit's are %q", rumor.Tags, want.Tags)
		}
		rumor.PubKey = input.Author
		if rumor.ID = rumor.ComputeID(); rumor.ID != want.ID {
			t.Fatalf("Rumor gave kind %d at %d with the text %q, the ID %s; the kit's is kind %d at %d with %q, %s",
				rumor.Kind, rumor.CreatedAt, rumor.Content, rumor.ID, want.Kind, want.CreatedAt, want.Content, want.ID)
		}
	})
}
