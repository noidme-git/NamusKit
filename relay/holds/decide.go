package holds

import (
	"slices"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
)

// Report is one report as the holds weigh it: the case the intake opened for it, who made it, and where its subject
// is.
type Report struct {
	// Case is the report's case: its subject, reason and class, and when it opened, its trail's first step, by the
	// operator's clock, never by the date the reporter's own event gives, which they choose.
	Case cases.Case
	// Reporter is who made the report, as the intake knew them when it came in; the zero Reporter for one who
	// stayed unknown.
	Reporter Reporter
	// Areas are the places of the report's subject, as geohashes, at as many lengths as its tags give; none for a
	// subject with no place.
	Areas []string
}

// Reporter is who made a report, as far as the holds need to know: never their key or a way to reach them.
type Reporter struct {
	// ID names the reporter the same way in each of their reports, and names nothing else: an opaque value, such as
	// a keyed hash of their key, so the holds count distinct reporters without knowing who they are. Empty for a
	// reporter who stayed unknown, who counts toward no number of reporters.
	ID string
	// Since is when the operator first saw the reporter's key; the zero time for a key it never saw before the
	// report.
	Since time.Time
	// Attested says the reporter was logged in, and attested as the operator's instance asks, when they reported.
	Attested bool
	// Standing says the operator trusts the reporter's reports: one of theirs holds, however many a rule asks for,
	// and however new their key.
	Standing bool
}

// Rule says which reports hold their subject at once. A rule that asks for no reporters lets any one person hold
// what they report, so a page names the reasons or classes it holds on; Rules refuses one that names neither. A
// report it applies to is one for a reason in Reasons, on a class in Classes, about a subject in one of Areas, each
// when the rule gives it; a rule that gives none of them applies to every report. Such a report holds its subject
// once Reporters distinct reporters who count have made one about it within the Window before it, or one with
// standing has; a rule that asks for no reporters holds on the report alone, whoever made it.
//
// A reporter counts when they gave an ID, were logged in and attested, and made no more than ReporterLimit reports,
// about anything, within the Window; and, unless they have standing, when the operator first saw their key at least
// MinReporterAge before they reported.
type Rule struct {
	// Name names the rule in the journal of each hold it makes, and in nothing a person outside the operator sees.
	Name string
	// Reasons are the catalogue's reasons the rule applies to; none for every reason.
	Reasons []string
	// Classes are the clock classes the rule applies to; none for every class.
	Classes []string
	// Areas are geohashes: the rule applies to a subject with a place at or within one of them, by its prefix; none
	// for every place, and a subject with none.
	Areas []string
	// Reporters is how many distinct reporters who count hold the subject; zero holds it on the report alone,
	// whoever made it.
	Reporters int
	// Window is how long before a report the reports that count with it, and toward a reporter's rate, were made.
	Window time.Duration
	// MinReporterAge is how long before their report the operator must have first seen a reporter's key for them to
	// count; zero for any key.
	MinReporterAge time.Duration
	// ReporterLimit is the most reports, about anything, a reporter makes within the Window and still counts; zero
	// for no limit.
	ReporterLimit int
	// Quarantine says the hold quarantines the photos the held events name, as well as holding the events.
	Quarantine bool
	// Queue names the staff queue the held case goes to, such as one only some of the operator's staff see, as the
	// operator's console names its queues; empty for its general queue.
	Queue string
}

// Decide is the first of rules that holds report, given the recent reports the operator received before it: at least
// those made within the longest of the rules' windows, about any subject. It's false when none holds, and always for
// no rules: nothing is held until a page names a rule.
func Decide(report Report, recent []Report, rules []Rule) (Rule, bool) {
	for _, rule := range rules {
		if rule.holds(report, recent) {
			return rule, true
		}
	}
	return Rule{}, false
}

// holds reports whether the rule holds report's subject, given recent.
func (r Rule) holds(report Report, recent []Report) bool {
	if !r.appliesTo(report) {
		return false
	}
	if r.Reporters <= 0 {
		return true
	}
	reports := r.within(report, recent)
	made := map[string]int{}
	for _, other := range reports {
		made[other.Reporter.ID]++
	}
	counted := map[string]bool{}
	for _, other := range reports {
		if other.Case.Subject != report.Case.Subject || !r.appliesTo(other) || !r.counts(other, made) {
			continue
		}
		if other.Reporter.Standing {
			return true
		}
		counted[other.Reporter.ID] = true
	}
	return len(counted) >= r.Reporters
}

// appliesTo reports whether report is for one of the rule's reasons, on one of its classes, about a subject in one
// of its areas, each when the rule gives them.
func (r Rule) appliesTo(report Report) bool {
	return (len(r.Reasons) == 0 || slices.Contains(r.Reasons, report.Case.Reason)) &&
		(len(r.Classes) == 0 || slices.Contains(r.Classes, report.Case.Class)) &&
		(len(r.Areas) == 0 || slices.ContainsFunc(report.Areas, r.isInArea))
}

// isInArea reports whether the geohash place is at or within one of the rule's areas.
func (r Rule) isInArea(place string) bool {
	return slices.ContainsFunc(r.Areas, func(area string) bool { return strings.HasPrefix(place, area) })
}

// within is report and the recent reports made within the rule's window before it, each once, by its case's ID.
func (r Rule) within(report Report, recent []Report) []Report {
	at := report.Case.Opened()
	reports := []Report{report}
	seen := map[string]bool{report.Case.ID: true}
	for _, other := range recent {
		opened := other.Case.Opened()
		if seen[other.Case.ID] || opened.After(at) || !opened.After(at.Add(-r.Window)) {
			continue
		}
		seen[other.Case.ID] = true
		reports = append(reports, other)
	}
	return reports
}

// counts reports whether other's reporter counts toward the rule's number: one who gave an ID, was logged in and
// attested, made no more reports within the window than the rule's limit, as made counts them by reporter, and has
// standing or a key the operator first saw long enough before they reported.
func (r Rule) counts(other Report, made map[string]int) bool {
	reporter := other.Reporter
	if reporter.ID == "" || !reporter.Attested || r.ReporterLimit > 0 && made[reporter.ID] > r.ReporterLimit {
		return false
	}
	if reporter.Standing || r.MinReporterAge <= 0 {
		return true
	}
	return !reporter.Since.IsZero() && !other.Case.Opened().Before(reporter.Since.Add(r.MinReporterAge))
}
