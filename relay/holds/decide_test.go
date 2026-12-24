package holds_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/holds"
)

// Public values the subjects name: an event ID made with NIP-19's sample key, and another event's ID, the SHA-256
// of "abc". The reasons, classes, areas and rule names are made up: an operator's page sets the real ones.
const (
	listing      = "eeaf6019d3539958822e623fa80fea5459003a6d9bfbf79014b01fd9bb11d46b"
	otherListing = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
)

// now is when the report being decided opened.
var now = time.Unix(1_800_000_000, 0).UTC()

// day is a day's time.
const day = 24 * time.Hour

// reportAbout is a report about the event id, for reason, on class, opened ago before now, by reporter: the case
// the intake opened, received, as the holds are asked about it.
func reportAbout(id, reason, class string, ago time.Duration, reporter holds.Reporter) holds.Report {
	caseID := "report-" + reporter.ID + "-" + id[:8] + "-" + ago.String()
	return holds.Report{
		Case: cases.Case{ID: caseID, Kind: cases.Report, Subject: cases.Subject{Type: cases.SubjectEvent, Value: id},
			Reason: reason, Class: class, Trail: []cases.Step{{State: cases.Received, At: now.Add(-ago)}}},
		Reporter: reporter,
	}
}

// veteran is a reporter whose key the operator first saw 90 days ago, logged in and attested.
func veteran(id string) holds.Reporter {
	return holds.Reporter{ID: id, Since: now.Add(-90 * day), Attested: true}
}

// fresh is a reporter whose key the operator first saw an hour ago, logged in and attested.
func fresh(id string) holds.Reporter {
	return holds.Reporter{ID: id, Since: now.Add(-time.Hour), Attested: true}
}

// anonymous is a reporter who stayed unknown.
var anonymous = holds.Reporter{}

func TestEachRuleHoldsTheReportsItNames(t *testing.T) {
	byReason := holds.Rule{Name: "hold.reason", Reasons: []string{"reason.short"}}
	byClass := holds.Rule{Name: "hold.class", Classes: []string{"class.short"}}
	byArea := holds.Rule{Name: "hold.area", Areas: []string{"u4pr"}}
	inArea := func(r holds.Report, areas ...string) holds.Report { r.Areas = areas; return r }
	tests := []struct {
		name   string
		rules  []holds.Rule
		report holds.Report
		want   string // the rule that holds; empty for none
	}{
		{"no rules hold nothing", nil, reportAbout(listing, "reason.short", "class.short", 0, veteran("a")), ""},
		{"a reason the rule names", []holds.Rule{byReason},
			reportAbout(listing, "reason.short", "class.long", 0, veteran("a")), "hold.reason"},
		{"a reason it doesn't name", []holds.Rule{byReason},
			reportAbout(listing, "reason.other", "class.short", 0, veteran("a")), ""},
		{"a class the rule names", []holds.Rule{byClass},
			reportAbout(listing, "reason.other", "class.short", 0, veteran("a")), "hold.class"},
		{"a class it doesn't name", []holds.Rule{byClass},
			reportAbout(listing, "reason.short", "class.long", 0, veteran("a")), ""},
		{"a case on no class", []holds.Rule{byClass}, reportAbout(listing, "reason.short", "", 0, veteran("a")), ""},
		{"a subject in an area the rule names, by its prefix", []holds.Rule{byArea},
			inArea(reportAbout(listing, "reason.other", "class.long", 0, veteran("a")), "u4", "u4pruy"),
			"hold.area"},
		{"a subject in another area", []holds.Rule{byArea},
			inArea(reportAbout(listing, "reason.other", "class.long", 0, veteran("a")), "u4pq", "u4pqzz"), ""},
		{"a subject in an area shorter than the rule's", []holds.Rule{byArea},
			inArea(reportAbout(listing, "reason.other", "class.long", 0, veteran("a")), "u4p"), ""},
		{"a subject with no place", []holds.Rule{byArea},
			reportAbout(listing, "reason.other", "class.long", 0, veteran("a")), ""},
		{"a rule that asks for no reporters holds on a report whoever made it", []holds.Rule{byClass},
			reportAbout(listing, "reason.other", "class.short", 0, anonymous), "hold.class"},
		{"every condition a rule gives", []holds.Rule{{Name: "hold.all", Reasons: []string{"reason.short"},
			Classes: []string{"class.short"}, Areas: []string{"u4pr"}}},
			inArea(reportAbout(listing, "reason.short", "class.short", 0, veteran("a")), "u4pruy"), "hold.all"},
		{"one condition it breaks", []holds.Rule{{Name: "hold.all", Reasons: []string{"reason.short"},
			Classes: []string{"class.short"}, Areas: []string{"u4pr"}}},
			inArea(reportAbout(listing, "reason.short", "class.long", 0, veteran("a")), "u4pruy"), ""},
		{"the first rule that holds", []holds.Rule{byReason, byClass, {Name: "hold.later",
			Classes: []string{"class.short"}}}, reportAbout(listing, "reason.other", "class.short", 0, veteran("a")),
			"hold.class"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			rule, held := holds.Decide(test.report, nil, test.rules)
			if held != (test.want != "") || rule.Name != test.want {
				t.Errorf("Decide = %q, %v; want %q", rule.Name, held, test.want)
			}
		})
	}
}

func TestReportersWhoCount(t *testing.T) {
	threshold := holds.Rule{Name: "hold.crowd", Reasons: []string{"reason.fraud"}, Reporters: 3, Window: day,
		MinReporterAge: 7 * day}
	about := func(reporter holds.Reporter, ago time.Duration) holds.Report {
		return reportAbout(listing, "reason.fraud", "class.long", ago, reporter)
	}
	unattested := veteran("c")
	unattested.Attested = false
	trusted := veteran("t")
	trusted.Standing = true
	trustedButNew := fresh("t")
	trustedButNew.Standing = true
	trustedButLoggedOut := trusted
	trustedButLoggedOut.Attested = false
	justOldEnough := holds.Reporter{ID: "c", Since: now.Add(-7 * day), Attested: true}
	neverSeen := holds.Reporter{ID: "c", Attested: true}
	tests := []struct {
		name   string
		report holds.Report
		recent []holds.Report
		held   bool
	}{
		{"three distinct reporters within the window", about(veteran("c"), 0),
			[]holds.Report{about(veteran("a"), 2*time.Hour), about(veteran("b"), time.Hour)}, true},
		{"two are not enough", about(veteran("c"), 0), []holds.Report{about(veteran("a"), time.Hour)}, false},
		{"a reporter too new to count", about(fresh("c"), 0),
			[]holds.Report{about(veteran("a"), 2*time.Hour), about(veteran("b"), time.Hour)}, false},
		{"a key the operator first saw just long enough ago", about(justOldEnough, 0),
			[]holds.Report{about(veteran("a"), 2*time.Hour), about(veteran("b"), time.Hour)}, true},
		{"a key the operator never saw", about(neverSeen, 0),
			[]holds.Report{about(veteran("a"), 2*time.Hour), about(veteran("b"), time.Hour)}, false},
		{"a reporter who stayed unknown", about(anonymous, 0),
			[]holds.Report{about(veteran("a"), 2*time.Hour), about(veteran("b"), time.Hour)}, false},
		{"a reporter who wasn't attested", about(unattested, 0),
			[]holds.Report{about(veteran("a"), 2*time.Hour), about(veteran("b"), time.Hour)}, false},
		{"one reporter three times", about(veteran("a"), 0),
			[]holds.Report{about(veteran("a"), 2*time.Hour), about(veteran("a"), time.Hour)}, false},
		{"a report just inside the window", about(veteran("c"), 0),
			[]holds.Report{about(veteran("a"), day-time.Second), about(veteran("b"), time.Hour)}, true},
		{"a report as old as the window", about(veteran("c"), 0),
			[]holds.Report{about(veteran("a"), day), about(veteran("b"), time.Hour)}, false},
		{"a report about another subject", about(veteran("c"), 0),
			[]holds.Report{reportAbout(otherListing, "reason.fraud", "class.long", time.Hour, veteran("a")),
				about(veteran("b"), time.Hour)}, false},
		{"a report for a reason the rule doesn't name", about(veteran("c"), 0),
			[]holds.Report{reportAbout(listing, "reason.other", "class.long", time.Hour, veteran("a")),
				about(veteran("b"), time.Hour)}, false},
		{"one reporter with standing", about(trusted, 0), nil, true},
		{"standing, on a key too new for the others", about(trustedButNew, 0), nil, true},
		{"standing, but not attested", about(trustedButLoggedOut, 0), nil, false},
		{"standing, in a report earlier in the window", about(veteran("c"), 0),
			[]holds.Report{about(trusted, time.Hour)}, true},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			rule, held := holds.Decide(test.report, test.recent, []holds.Rule{threshold})
			if held != test.held || held && rule.Name != threshold.Name {
				t.Errorf("Decide = %q, %v; want held %v", rule.Name, held, test.held)
			}
		})
	}
}

func TestAReporterOverTheRateCountsForNone(t *testing.T) {
	rule := holds.Rule{Name: "hold.crowd", Reporters: 2, Window: day, ReporterLimit: 3}
	about := func(id string, reporter holds.Reporter, ago time.Duration) holds.Report {
		return reportAbout(id, "reason.fraud", "class.long", ago, reporter)
	}
	// subjects are events of the made-up IDs 64 hex digits long, so each report is about another subject.
	subject := func(n byte) string {
		id := []byte(otherListing)
		id[0] = "0123456789"[n]
		return string(id)
	}
	tests := []struct {
		name   string
		recent []holds.Report
		held   bool
	}{
		{"within the rate", []holds.Report{about(listing, veteran("a"), time.Hour),
			about(subject(1), veteran("b"), 3*time.Hour), about(subject(2), veteran("b"), 4*time.Hour)}, true},
		{"over the rate", []holds.Report{about(listing, veteran("a"), time.Hour),
			about(subject(1), veteran("b"), 3*time.Hour), about(subject(2), veteran("b"), 4*time.Hour),
			about(subject(3), veteran("b"), 5*time.Hour)}, false},
		{"over the rate, before the window", []holds.Report{about(listing, veteran("a"), time.Hour),
			about(subject(1), veteran("b"), 3*time.Hour), about(subject(2), veteran("b"), 4*time.Hour),
			about(subject(3), veteran("b"), day)}, true},
		{"the same report given twice counts once", []holds.Report{about(listing, veteran("a"), time.Hour),
			about(subject(1), veteran("b"), 3*time.Hour), about(subject(2), veteran("b"), 4*time.Hour),
			about(subject(2), veteran("b"), 4*time.Hour)}, true},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			report := about(listing, veteran("b"), 0)
			if _, held := holds.Decide(report, test.recent, []holds.Rule{rule}); held != test.held {
				t.Errorf("Decide held %v; want %v", held, test.held)
			}
		})
	}
}
