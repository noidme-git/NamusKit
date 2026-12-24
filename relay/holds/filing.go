package holds

import (
	"encoding/json"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// What a filing refuses.
const (
	// ErrNotRemoved is a filing of a case that doesn't stand decided, or that its takedown wasn't planned for.
	ErrNotRemoved Error = "holds: a filing of a case that doesn't stand decided by its takedown"
	// ErrNoClock is a filing on a class the table names no clock of resolution for.
	ErrNoClock Error = "holds: a filing on a class the table names no clock of resolution for"
)

// Filing is the package of a case, decided by a takedown, that an operator files with an authority, as the law may
// ask within a set time of the removal: the case's ticket, class and reason, what it was about, what was removed by
// ID, address and hash, the key that posted it, when the case opened, was held and its subject removed, and when the
// filing is due. It names the reporter in no way, not even by a sealed reference, so a person who reported without
// saying who they are stays unknown in every copy of it; nor does it carry the evidence, or any material: hashes
// stand for the photos. Its JSON is written as MarshalJSON gives it, for the staff who file it.
type Filing struct {
	// Ticket is the case's ticket number, as cases.TicketNumber writes it.
	Ticket string
	// Class is the case's clock class; empty for none.
	Class string
	// Reason is the case's reason, in the operator's catalogue.
	Reason string
	// Subject is what the case was about.
	Subject cases.Subject
	// Source is the key that posted the subject, as 64 lowercase hex digits; empty when it isn't known.
	Source string
	// Events are the events removed, by ID: the subject's, and its copies the hold store held.
	Events []string
	// Addresses are the addresses whose every version was removed.
	Addresses []string
	// Blobs are the blobs removed, by SHA-256: the blob the subject was, or the photos its events named that the
	// takedown removed (plans.Takedown.RemovedPhotos). A photo it kept, which another live event names, isn't one.
	Blobs []string
	// Opened is when the case opened.
	Opened time.Time
	// Held is when the case was first held; the zero time for one never held.
	Held time.Time
	// Removed is when the takedown removed the subject: the time of the move that decided the case.
	Removed time.Time
	// Due is when the filing must be made, by its class's clock; the zero time for a filing on no clock.
	Due time.Time
}

// FilingOf is the filing of the case c, which takedown decided, due by the clock class names in the instance's
// table, counted from the removal: the clock's resolution. c is the case as it stands once the takedown's plan has
// run: decided, the takedown's move its last step, whose time is the removal's. takedown is the takedown planned for
// it (package plans), which says who posted the subject, its address, the photos it named and its held copies.
//
// It refuses a case that doesn't stand decided, or that the takedown wasn't planned for (ErrNotRemoved); a class the
// table names no clock of resolution for (ErrNoClock), where an empty class asks for none, and gives no due time;
// and photos the takedown's plan refuses (plans.ErrValue, plans.ErrPhoto).
func FilingOf(c cases.Case, takedown plans.Takedown, class string, table cases.Table) (Filing, error) {
	if c.State() != cases.Decided || c.ID == "" || c.ID != takedown.Case.ID {
		return Filing{}, ErrNotRemoved
	}
	photos, err := takedown.RemovedPhotos()
	if err != nil {
		return Filing{}, err
	}
	removed := c.Trail[len(c.Trail)-1].At
	var due time.Time
	if class != "" {
		due = table[class].Due(removed).Resolve
		if due.IsZero() {
			return Filing{}, ErrNoClock
		}
	}
	filing := Filing{Ticket: cases.TicketNumberOf(c.ID).String(), Class: c.Class, Reason: c.Reason,
		Subject: c.Subject, Source: sourceOf(c.Subject, takedown), Opened: c.Opened(), Removed: removed, Due: due}
	if at := slices.IndexFunc(c.Trail, func(step cases.Step) bool { return step.State == cases.Held }); at >= 0 {
		filing.Held = c.Trail[at].At
	}
	switch c.Subject.Type {
	case cases.SubjectEvent:
		filing.Events = []string{c.Subject.Value}
	case cases.SubjectAddress:
		filing.Addresses = []string{c.Subject.Value}
	case cases.SubjectBlob:
		filing.Blobs = []string{c.Subject.Value}
	}
	if takedown.Address != "" {
		filing.Addresses = appendNew(filing.Addresses, takedown.Address)
	}
	filing.Events = appendNew(filing.Events, takedown.Held...)
	for _, photo := range photos {
		filing.Blobs = appendNew(filing.Blobs, photo.Hash)
	}
	return filing, nil
}

// sourceOf is the key that posted subject: the takedown's author, when it gives one, or else the key a key or an
// address names; empty when none says.
func sourceOf(subject cases.Subject, takedown plans.Takedown) string {
	if takedown.Author != "" {
		return takedown.Author
	}
	switch subject.Type {
	case cases.SubjectKey:
		return subject.Value
	case cases.SubjectAddress:
		if address, err := nostr.ParseAddress(subject.Value); err == nil {
			return address.PubKey
		}
	}
	if address, err := nostr.ParseAddress(takedown.Address); err == nil {
		return address.PubKey
	}
	return ""
}

// appendNew is values appended to list, leaving out each value list already holds.
func appendNew(list []string, values ...string) []string {
	for _, value := range values {
		if !slices.Contains(list, value) {
			list = append(list, value)
		}
	}
	return list
}

// MarshalJSON writes the filing as one JSON object: ticket, reason and subject, which every filing gives, and class,
// source, events, addresses, blobs, opened, held, removed and due, each left out when it has none; times as whole
// seconds since 1970.
func (f Filing) MarshalJSON() ([]byte, error) {
	wire := wireFiling{Ticket: f.Ticket, Class: f.Class, Reason: f.Reason,
		Subject: wireSubject{Type: string(f.Subject.Type), Value: f.Subject.Value}, Source: f.Source,
		Events: f.Events, Addresses: f.Addresses, Blobs: f.Blobs, Opened: seconds(f.Opened), Held: seconds(f.Held),
		Removed: seconds(f.Removed), Due: seconds(f.Due)}
	return json.Marshal(wire)
}

// wireFiling is a filing as its JSON holds it. It has no field for a reporter, so none can be written.
type wireFiling struct {
	Ticket    string      `json:"ticket"`
	Class     string      `json:"class,omitempty"`
	Reason    string      `json:"reason"`
	Subject   wireSubject `json:"subject"`
	Source    string      `json:"source,omitempty"`
	Events    []string    `json:"events,omitempty"`
	Addresses []string    `json:"addresses,omitempty"`
	Blobs     []string    `json:"blobs,omitempty"`
	Opened    *int64      `json:"opened,omitempty"`
	Held      *int64      `json:"held,omitempty"`
	Removed   *int64      `json:"removed,omitempty"`
	Due       *int64      `json:"due,omitempty"`
}

// wireSubject is a filing's subject as its JSON holds it.
type wireSubject struct {
	Type  string `json:"type"`
	Value string `json:"value"`
}

// seconds is a pointer to t's seconds since 1970, or nil for the zero time.
func seconds(t time.Time) *int64 {
	if t.IsZero() {
		return nil
	}
	s := t.Unix()
	return &s
}
