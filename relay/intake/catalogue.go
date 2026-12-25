package intake

import (
	"slices"
	"time"
)

// Catalogue is the operator's report catalogue: the reasons a person may report something for, for each kind of
// subject; the clocks that say how soon the operator answers; and who answers. The operator publishes it, signed, for
// people's devices, and its intake reads the same document (ParseCatalogue), so a report is checked against the
// reasons the reporter was shown.
type Catalogue struct {
	// Version is the catalogue's version, as the operator counts them.
	Version int64
	// Issued is when the operator issued it, in UTC.
	Issued time.Time
	// Language is the language its words are in: the one picked from those the document offers.
	Language string
	// Reasons are the reasons, in the document's order.
	Reasons []Reason
	// Clocks are the response clocks its reasons name, in the document's order.
	Clocks []Clock
	// Contact is who answers reports, as the operator names them; nil when the document names none.
	Contact *Contact
	// AppealRoute is where a person appeals a decision, an absolute link; empty when the document gives none.
	AppealRoute string
}

// Reason is one reason a person may report something for.
type Reason struct {
	// ID names the reason, as reports and cases give it: 1 to 128 bytes of UTF-8.
	ID string
	// Title is what a person picks, in the catalogue's language.
	Title string
	// Summary says more about it, in the catalogue's language; empty for none.
	Summary string
	// Subjects are the kinds of subject a person may report for it, in the order person, item, message, media.
	Subjects []SubjectKind
	// ClockID names the clock in the catalogue's Clocks that says how soon a report for it is answered, and the
	// class its case runs on; empty for none.
	ClockID string
	// RequiresDetails says a report for it must say what happened.
	RequiresDetails bool
	// Anonymous says its reports are made by a key the reporter's device makes for each, so the operator doesn't
	// learn who made them.
	Anonymous bool
	// Pinned says it's listed first, before the reasons in groups.
	Pinned bool
	// Asks are what a report for it asks the reporter for, in the order onBehalf, contact, links, evidence.
	Asks []Ask
	// Group is the title of the group it's listed in, in the catalogue's language; empty for none.
	Group string
	// Extras are values the operator's apps read, such as the NIP-56 category a reason's reports go under; nil for
	// none.
	Extras map[string]string
}

// Covers reports whether a person may report a subject of kind for the reason.
func (r Reason) Covers(kind SubjectKind) bool {
	return slices.Contains(r.Subjects, kind)
}

// Ask is something a report asks the reporter for.
type Ask string

// The four asks.
const (
	// AskOnBehalf asks whether they report for someone else.
	AskOnBehalf Ask = "onBehalf"
	// AskContact asks how they may be reached.
	AskContact Ask = "contact"
	// AskLinks asks for links.
	AskLinks Ask = "links"
	// AskEvidence asks for evidence: messages, media or links.
	AskEvidence Ask = "evidence"
)

// asks are the four asks, in the order a reason lists them.
func asks() []Ask {
	return []Ask{AskOnBehalf, AskContact, AskLinks, AskEvidence}
}

// Clock is a response clock: how soon the operator promises to acknowledge a report, and to resolve it.
type Clock struct {
	// ID names the clock, as a reason names it: 1 to 128 bytes of UTF-8.
	ID string
	// AcknowledgeWithin is how soon a report is acknowledged, in whole seconds; zero for no promise.
	AcknowledgeWithin time.Duration
	// ResolveWithin is how soon a report is resolved, in whole seconds; zero for no promise.
	ResolveWithin time.Duration
}

// Contact is who answers reports, as the catalogue names them, such as a complaints officer.
type Contact struct {
	// Title is what they are, in the catalogue's language.
	Title string
	// Name, Email, Phone and Address reach them; each empty when the catalogue gives none.
	Name, Email, Phone, Address string
	// URL is a page about them, an absolute link; empty for none.
	URL string
}

// Reason returns the catalogue's reason named id, and whether it has one.
func (c Catalogue) Reason(id string) (Reason, bool) {
	for _, reason := range c.Reasons {
		if reason.ID == id {
			return reason, true
		}
	}
	return Reason{}, false
}

// Group is a group of reasons, listed after the first ones under its title.
type Group struct {
	// Title is the group's title, in the catalogue's language.
	Title string
	// Reasons are the group's reasons, in the catalogue's order.
	Reasons []Reason
}

// ReasonsFor is what a person reporting a subject of kind is offered, as the kits list it: first, the pinned reasons,
// then those in no group, each in the catalogue's order; then the groups, in the order the catalogue first names each,
// with their reasons in its order. A group with no reason for kind is left out.
func (c Catalogue) ReasonsFor(kind SubjectKind) (first []Reason, groups []Group) {
	var unpinned []Reason
	for _, reason := range c.Reasons {
		switch {
		case !reason.Covers(kind):
		case reason.Pinned:
			first = append(first, reason)
		case reason.Group == "":
			unpinned = append(unpinned, reason)
		default:
			index := slices.IndexFunc(groups, func(group Group) bool { return group.Title == reason.Group })
			if index < 0 {
				index = len(groups)
				groups = append(groups, Group{Title: reason.Group})
			}
			groups[index].Reasons = append(groups[index].Reasons, reason)
		}
	}
	return append(first, unpinned...), groups
}
