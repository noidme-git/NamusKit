package notices

import (
	"context"
	"io/fs"
	"maps"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// privateMessage is the kind of a private chat message (NIP-17), which a notice is.
const privateMessage nostr.Kind = 14

// Notices writes an operator's private notices about its moderators' decisions: each a private chat message (NIP-17,
// kind 14) from the operator's key to one person's, in the words the operator's page gives, gift-wrapped (NIP-59)
// through the operator's Mailbox, which holds the key. It's made once, from the page's options, and several
// goroutines may use it at once.
type Notices struct {
	mailbox      contract.Mailbox
	templates    templates
	titles       Titles
	appealWithin time.Duration // zero for no appeal
	appealRoute  string
	zone         *time.Location
	decision     string // the decision push's template; "" for none
}

// Options say how an operator's notices are worded, and the appeal they offer.
type Options struct {
	// Templates are the page's template files: a folder for each language, named by its language tag, such as en or
	// zh-Hans, holding a file for each notice and nothing else but hidden files. Each is in text/template's syntax,
	// and writes Fields: author-removed.tmpl, author-held.tmpl, author-approved.tmpl, reporter-acknowledged.tmpl,
	// reporter-removed.tmpl, reporter-held.tmpl and reporter-approved.tmpl. New reads them once.
	Templates fs.FS
	// Fallback are the languages, in order, a notice is written in when its subject's language isn't one of the
	// page's, or it gives none: one or more of the folders of Templates, each once, named in any case.
	Fallback []string
	// Titles are the operator's reasons' titles, as its catalogue words them.
	Titles Titles
	// AppealWithin is how long the person a decision goes against has to appeal it, from when it's decided, as the
	// operator's rules promise: the author, of a removal, and the reporter, of an approval. Zero offers no appeal.
	AppealWithin time.Duration
	// AppealRoute is the link to the body outside the operator that a person may appeal a decision to next: an
	// https link with a host and no user, such as https://example.org/appeal; empty for none. A notice of a decision
	// that offers an appeal gives its deadline and this route, so the two are given together, or neither.
	AppealRoute string
	// Zone is the zone a notice's words give its times in, such as the operator's; UTC when nil. Its tags give them
	// in seconds, which have no zone.
	Zone *time.Location
	// DecisionTemplate names the push relay's template that wakes an author's device when a notice of a decision on
	// what they posted waits for them, such as listing.decision in a listings page's set: 1 to 128 ASCII letters,
	// digits, and - _ . or :; empty for none. A decision push asks for a collapse ID of its own for each case
	// (DecisionPush), so the template takes the collapse ID a request asks for, with no prefix, as listing.decision
	// does.
	DecisionTemplate string
}

// Titles are an operator's reasons' titles, by the reason's ID and then by language tag, as the folders of the page's
// templates name them, in the words of its catalogue, such as Titles["spam"]["en"]: a removal's notice gives its
// reason's title in each language it's written in.
type Titles map[string]map[string]string

// clone is a copy of t that shares nothing with it.
func (t Titles) clone() Titles {
	copied := make(Titles, len(t))
	for reason, byLanguage := range t {
		copied[reason] = maps.Clone(byLanguage)
	}
	return copied
}

// New makes the notices the operator's mailbox writes, in the words options give, of which it keeps its own copy. It
// refuses, with an Error, options with no mailbox or no template files (ErrOptions), template files it can't write
// every notice with (ErrTemplates), fallback languages that aren't one or more of their folders, each once
// (ErrFallback), an appeal offered without its deadline or its route (ErrAppeal), and a decision template that
// isn't a name (ErrPush).
func New(mailbox contract.Mailbox, options Options) (*Notices, error) {
	if mailbox == nil || options.Templates == nil {
		return nil, ErrOptions
	}
	read, err := parseTemplates(options.Templates, options.Fallback)
	if err != nil {
		return nil, err
	}
	if !isAppeal(options.AppealWithin, options.AppealRoute) {
		return nil, ErrAppeal
	}
	if options.DecisionTemplate != "" && !isName(options.DecisionTemplate) {
		return nil, ErrPush
	}
	zone := options.Zone
	if zone == nil {
		zone = time.UTC
	}
	return &Notices{mailbox: mailbox, templates: read, titles: options.Titles.clone(),
		appealWithin: options.AppealWithin, appealRoute: options.AppealRoute, zone: zone,
		decision: options.DecisionTemplate}, nil
}

// isAppeal reports whether within and route are an appeal a notice can offer, or none: a time after the decision and
// an https link with a host and no user, written as it reads, so the link a person is given is the one checked; or
// neither.
func isAppeal(within time.Duration, route string) bool {
	if within == 0 && route == "" {
		return true
	}
	link, err := url.Parse(route)
	return within > 0 && err == nil && link.Scheme == "https" && link.Hostname() != "" && link.User == nil &&
		link.String() == route
}

// Notice is what one notice tells one person about a case.
type Notice struct {
	// Case is the case, as it stands before what the notice tells is done: its ID gives the ticket number, its trail
	// where it stands, and its due times when the operator promises to decide it by.
	Case cases.Case
	// Outcome is what the notice tells was done to the case's subject: removed, held or approved, as a plan's notify
	// step gives it; or, on a reporter's update, none, which tells them their report is acknowledged.
	Outcome plans.Outcome
	// Why is the decision's reason, its ID in the operator's catalogue, as the plan gives it (plans.Plan.Why): a
	// removal's notice gives it, with its title. An approval or a hold gives none.
	Why string
	// To is the key the notice is for, as 64 lowercase hex digits: the author's, or the one the reporter's report
	// came from.
	To string
	// Language is the language tag of the case's subject, as the caller reads it, such as hi or hi-IN; empty for
	// none. A notice is written in the page's language it finds, by RFC 4647's lookup, or else in the fallback
	// languages, one after the other, a blank line between them.
	Language string
	// Digest is the digest of the reporter's report as the operator recorded it, as 64 lowercase hex digits, which
	// their device checks against its own copy: an acknowledgement gives it. An author's notice takes none.
	Digest string
	// At is when the notice is written: its date, and its decision's. The same notice given the same At is the same
	// message, so a step run again sends one the recipient's app has already, under the same ID.
	At time.Time
}

// audience is whom a notice is for: the author of what its case is about, or its reporter. It names their templates.
type audience string

// The two audiences.
const (
	toAuthor   audience = "author"
	toReporter audience = "reporter"
)

// AuthorNotice writes the notice that tells the author of what notice.Case is about what was done to it: removed,
// with the reason's ID and title, and the appeal the operator offers; held, while the operator decides; or approved.
// It returns the gift wrap that carries it to notice.To, which the caller publishes. It refuses, with an Error and
// before it wraps anything, a notice with no outcome (ErrOutcome), one with a digest (ErrDigest), and what
// ReporterUpdate refuses. A refusal from the mailbox is returned as it is.
func (n *Notices) AuthorNotice(ctx context.Context, notice Notice) (nostr.Event, error) {
	switch {
	case notice.Outcome == "":
		return nostr.Event{}, ErrOutcome
	case notice.Digest != "":
		return nostr.Event{}, ErrDigest
	}
	return n.write(ctx, notice, toAuthor)
}

// ReporterUpdate writes the update that tells the reporter of notice.Case the word on their ticket: acknowledged,
// with when the operator promises to decide it by and the digest of their report as recorded, for a notice with no
// outcome; or what was done to the case's subject: removed, with the reason; held; or approved, with the appeal the
// operator offers. It returns the gift wrap that carries it to notice.To, which the caller publishes. It refuses,
// with an Error and before it wraps anything, an outcome it doesn't tell (ErrOutcome); a digest that isn't 64
// lowercase hex digits (ErrDigest); a recipient that isn't a key (ErrRecipient); a time an event can't give, or an
// appeal ending after one (ErrTime); a case package cases refuses to write (ErrCase), or that can't stand where the
// notice says (ErrMove); and a removal with no reason, or none with a title in each language the notice is written
// in (ErrReason). A refusal from the mailbox is returned as it is.
func (n *Notices) ReporterUpdate(ctx context.Context, notice Notice) (nostr.Event, error) {
	return n.write(ctx, notice, toReporter)
}

// write writes notice for audience and wraps it to its recipient.
func (n *Notices) write(ctx context.Context, notice Notice, to audience) (nostr.Event, error) {
	told, err := n.updateOf(notice, to)
	if err != nil {
		return nostr.Event{}, err
	}
	languages := n.templates.languagesFor(notice.Language)
	reasons, err := n.reasonTitles(told, languages)
	if err != nil {
		return nostr.Event{}, err
	}
	name := templateName(to, notice.Outcome)
	var text strings.Builder
	for i, language := range languages {
		if i > 0 {
			text.WriteString(languageBreak)
		}
		if err := language.write(&text, name, told.fields(reasons[i], n.zone)); err != nil {
			return nostr.Event{}, err
		}
	}
	rumor := nostr.Event{CreatedAt: notice.At.Unix(), Kind: privateMessage, Tags: told.tags(notice.To, reasons[0]),
		Content: text.String()}
	return n.mailbox.Wrap(ctx, rumor, notice.To)
}

// reasonTitles are the titles of told's reason in each of languages, in order: empty for an update that gives no
// reason. It refuses a reason with no title in one of them (ErrReason).
func (n *Notices) reasonTitles(told update, languages []language) ([]string, error) {
	reasons := make([]string, len(languages))
	if told.decision == nil || told.decision.reason == "" {
		return reasons, nil
	}
	for i, language := range languages {
		if reasons[i] = n.titles[told.decision.reason][language.tag]; reasons[i] == "" {
			return nil, ErrReason
		}
	}
	return reasons, nil
}

// templateName names the template that writes a notice of outcome for audience to: such as author-removed, or
// reporter-acknowledged for a reporter's update that tells no outcome.
func templateName(to audience, outcome plans.Outcome) string {
	if outcome == "" {
		return string(to) + "-acknowledged"
	}
	return string(to) + "-" + string(outcome)
}

// noticeNames are the names of the templates each of a page's languages gives: one for each notice.
func noticeNames() []string {
	return []string{
		templateName(toAuthor, plans.OutcomeRemoved), templateName(toAuthor, plans.OutcomeHeld),
		templateName(toAuthor, plans.OutcomeApproved), templateName(toReporter, ""),
		templateName(toReporter, plans.OutcomeRemoved), templateName(toReporter, plans.OutcomeHeld),
		templateName(toReporter, plans.OutcomeApproved),
	}
}

// update is a ticket's update as a notice's tags carry it, in the words a moderation-aware app reads them.
type update struct {
	ticket   cases.TicketNumber
	state    cases.TicketState
	due      time.Time // when the operator promises to decide by; zero for none
	digest   string    // the report's digest as recorded; "" for none
	decision *decision // nil for none
}

// decision is what an update tells of a decision.
type decision struct {
	outcome plans.Outcome
	decided time.Time
	reason  string  // the reason's ID; "" for none
	appeal  *appeal // nil for none
}

// appeal is the appeal a decision offers: open, until a time, to a route outside the operator.
type appeal struct {
	until time.Time
	route string
}

// updateOf is the update notice tells audience to, or the refusal of a notice that can't tell one.
func (n *Notices) updateOf(notice Notice, to audience) (update, error) {
	switch {
	case notice.Outcome != "" && notice.Outcome != plans.OutcomeRemoved && notice.Outcome != plans.OutcomeHeld &&
		notice.Outcome != plans.OutcomeApproved:
		return update{}, ErrOutcome
	case notice.Digest != "" && !isHex64(notice.Digest):
		return update{}, ErrDigest
	case !isHex64(notice.To):
		return update{}, ErrRecipient
	case !isEventTime(notice.At):
		return update{}, ErrTime
	case notice.Outcome == plans.OutcomeRemoved && notice.Why == "":
		return update{}, ErrReason
	}
	state, err := toldState(notice.Case, notice.Outcome)
	if err != nil {
		return update{}, err
	}
	told := update{ticket: cases.TicketNumberOf(notice.Case.ID), state: state, digest: notice.Digest}
	if state == cases.TicketAcknowledged {
		told.due = notice.Case.Due.Resolve
	}
	switch notice.Outcome {
	case plans.OutcomeRemoved:
		told.decision = &decision{outcome: notice.Outcome, decided: notice.At, reason: notice.Why}
	case plans.OutcomeApproved:
		told.decision = &decision{outcome: notice.Outcome, decided: notice.At}
	}
	if d := told.decision; d != nil && n.appealWithin > 0 && goesAgainst(d.outcome, to) {
		d.appeal = &appeal{until: d.decided.Add(n.appealWithin), route: n.appealRoute}
		if !isEventTime(d.appeal.until) {
			return update{}, ErrTime
		}
	}
	return told, nil
}

// goesAgainst reports whether a decision of outcome goes against audience to, who may then appeal it: a removal goes
// against the author, and an approval against the reporter.
func goesAgainst(outcome plans.Outcome, to audience) bool {
	return outcome == plans.OutcomeRemoved && to == toAuthor || outcome == plans.OutcomeApproved && to == toReporter
}

// toldState is where c stands, as a reporter's device names a ticket's states, once what a notice of outcome tells
// is done: acknowledged, for an acknowledgement; held, for a hold; and decided, for a removal or an approval. It
// refuses a case package cases refuses to write (ErrCase), and one that can't move there (ErrMove).
func toldState(c cases.Case, outcome plans.Outcome) (cases.TicketState, error) {
	if _, err := c.MarshalJSON(); err != nil {
		return "", ErrCase
	}
	to := cases.Acknowledged
	switch outcome {
	case plans.OutcomeHeld:
		to = cases.Held
	case plans.OutcomeRemoved, plans.OutcomeApproved:
		to = cases.Decided
	}
	if c.State() == to {
		return c.TicketState(), nil
	}
	moved, err := c.Move(to, c.Trail[len(c.Trail)-1].At)
	if err != nil {
		return "", ErrMove
	}
	return moved.TicketState(), nil
}

// fields are what a template writes the update with, reason being its reason's title in the template's language, and
// its times in zone.
func (u update) fields(reason string, zone *time.Location) Fields {
	fields := Fields{Ticket: u.ticket.String(), Reason: reason, Due: u.due.In(zone)}
	if u.decision != nil && u.decision.appeal != nil {
		fields.AppealUntil, fields.AppealRoute = u.decision.appeal.until.In(zone), u.decision.appeal.route
	}
	return fields
}

// tags are the update's tags, to the key to, with reason, its reason's title, in the order a moderation-aware app's
// ticket-update coding writes them: the recipient, the ticket and its state, its due time and digest when it has
// them, then its decision's outcome, date and reason, and the appeal it offers, open, with its deadline and route.
func (u update) tags(to, reason string) [][]string {
	tags := [][]string{{"p", to}, {"ticket", u.ticket.String()}, {"state", string(u.state)}}
	if !u.due.IsZero() {
		tags = append(tags, []string{"due", seconds(u.due)})
	}
	if u.digest != "" {
		tags = append(tags, []string{"digest", u.digest})
	}
	if d := u.decision; d != nil {
		tags = append(tags, []string{"outcome", string(d.outcome)}, []string{"decided", seconds(d.decided)})
		if d.reason != "" {
			tags = append(tags, []string{"reason", d.reason, reason})
		}
		if a := d.appeal; a != nil {
			tags = append(tags, []string{"appeal", "open"}, []string{"appeal-until", seconds(a.until)},
				[]string{"appeal-route", a.route})
		}
	}
	return tags
}

// seconds is t in whole seconds since 1970, in decimal digits, as a tag gives a time.
func seconds(t time.Time) string {
	return strconv.FormatInt(t.Unix(), 10)
}

// largestTime is 2^53 − 1, the latest second an event may give: the largest integer every JSON reader holds exactly.
const largestTime = 1<<53 - 1

// isEventTime reports whether t is a time an event gives: from 1970 to 2^53 − 1 seconds after.
func isEventTime(t time.Time) bool {
	return !t.IsZero() && t.Unix() >= 0 && t.Unix() <= largestTime
}

// isHex64 reports whether text is 64 lowercase hex digits: a key, an event's ID or a SHA-256.
func isHex64(text string) bool {
	if len(text) != 64 {
		return false
	}
	for _, c := range []byte(text) {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}
