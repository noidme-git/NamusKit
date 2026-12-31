package notices

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// TicketUpdate is the word on a ticket an operator sends the reporter's device, as the device's ticket-update coding
// reads it from a private chat message's tags (NIP-17, kind 14): the ticket and its state, and when the update gives
// them, when the operator promises to decide by, the digest of the report as recorded, and the decision. Rumor writes
// it; Notices writes each update it sends with it, and a caller may write any other the device reads, such as a failed
// ticket's.
type TicketUpdate struct {
	// Ticket is the ticket's number.
	Ticket cases.TicketNumber
	// State is the ticket's state as the device names it: one a case gives (cases.TicketState), or one of the device's
	// own, such as failed, for a report refused before any case opened.
	State cases.TicketState
	// Date is when the update is written: the message's date.
	Date time.Time
	// Due is when the operator promises to decide by; the zero time for no promise.
	Due time.Time
	// Digest is the report's record digest, as 64 lowercase hex digits; empty for none.
	Digest string
	// Decision is the decision the update tells of; nil for none.
	Decision *Decision
}

// Decision is a decision a ticket's update tells of.
type Decision struct {
	// Outcome is what was decided, in the device's word for it, such as removed, approved or restricted.
	Outcome string
	// Decided is when it was decided.
	Decided time.Time
	// Automated says no person decided it.
	Automated bool
	// Reasons are its reasons, in the order the person reads them; none for none.
	Reasons []Reason
	// Appeal is where an appeal against it stands; nil for none.
	Appeal *Appeal
}

// Reason is one of a decision's reasons.
type Reason struct {
	// ID is the reason's ID in the operator's catalogue.
	ID string
	// Title is the reason's title, in the words the person reads.
	Title string
	// Details are what the operator adds about it; empty for none.
	Details string
}

// Appeal is where an appeal against a decision stands.
type Appeal struct {
	// State is the appeal's state, as the device names it: open, pending, upheld or overturned.
	State string
	// Until is when an open appeal must be made by; the zero time for none.
	Until time.Time
	// Route is the link to the body outside the operator that hears an appeal; empty for none.
	Route string
}

// Rumor is the update as the private chat message that carries it to the key to, with text, what the person reads:
// unsigned, with no key or ID, which the mailbox's Wrap sets. Its tags come in the order the device's coding writes
// them: the recipient, the ticket and its state; the due time and the digest, when it has them; then, for a decision,
// its outcome and date, automated when no person decided it, a reason tag for each reason, with its details after its
// title when it has some, and the appeal's state, deadline and route, each when it has one. Times are whole seconds
// since 1970, in decimal digits. It writes what it's given: Notices checks each notice before it writes one.
func (u TicketUpdate) Rumor(to, text string) nostr.Event {
	tags := [][]string{{"p", to}, {"ticket", u.Ticket.String()}, {"state", string(u.State)}}
	if !u.Due.IsZero() {
		tags = append(tags, []string{"due", seconds(u.Due)})
	}
	if u.Digest != "" {
		tags = append(tags, []string{"digest", u.Digest})
	}
	if d := u.Decision; d != nil {
		tags = append(tags, []string{"outcome", d.Outcome}, []string{"decided", seconds(d.Decided)})
		if d.Automated {
			tags = append(tags, []string{"automated", "true"})
		}
		for _, reason := range d.Reasons {
			tag := []string{"reason", reason.ID, reason.Title}
			if reason.Details != "" {
				tag = append(tag, reason.Details)
			}
			tags = append(tags, tag)
		}
		if a := d.Appeal; a != nil {
			tags = append(tags, []string{"appeal", a.State})
			if !a.Until.IsZero() {
				tags = append(tags, []string{"appeal-until", seconds(a.Until)})
			}
			if a.Route != "" {
				tags = append(tags, []string{"appeal-route", a.Route})
			}
		}
	}
	return nostr.Event{CreatedAt: u.Date.Unix(), Kind: privateMessage, Tags: tags, Content: text}
}
