package intake

import (
	"context"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/holds"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
)

// Records are what the operator's records say beyond a report itself, which the automatic holds weigh it by (package
// holds), through an adapter the program writes: when the operator first saw the key a report came from, as its write
// policy records keys; whether it gives that key's reports standing, as its page lists them; and where the report's
// subject is, as the relay's copy of it tags it.
type Records interface {
	// FirstSeen returns when the operator first saw key, a public key as 64 lowercase hex digits; the zero time for a
	// key it has never seen.
	FirstSeen(ctx context.Context, key string) (time.Time, error)
	// HasStanding reports whether the operator gives the reports of key, a public key as 64 lowercase hex digits,
	// standing: one of them holds what it's about, however many reporters a rule asks for.
	HasStanding(ctx context.Context, key string) (bool, error)
	// Areas returns where subject is, as geohashes, at as many lengths as its tags give, such as the g tags of the
	// events it names; none for a subject with no place, or one the relay doesn't hold.
	Areas(ctx context.Context, subject cases.Subject) ([]string, error)
}

// mostRecent is how many reports an intake remembers for the holds at once, so its memory stays bounded: past it, it
// forgets the oldest, which then counts toward no rule.
const mostRecent = 1 << 16

// scopeHolds is the scope of the keyed hashes the holds tell reporters apart by.
const scopeHolds ratelimit.Scope = "holds"

// holding weighs cases for the automatic holds, and remembers the reports it weighed for as long as the rules' windows
// count them, none from before the intake started: so after a restart, a rule counts its reporters afresh.
type holding struct {
	rules   func() holds.Rules // nil for none
	records Records
	keyer   ratelimit.Keyer
	recent  []holds.Report // the oldest first; under the intake's lock
}

// look returns what the holds weigh a case by, but the case itself: who reported it, as the records know reporter,
// the key the report came from, and as origin, where it came from, shows them; and where subject, the case's
// subject, is. It returns the rules as they stand now too, and asks the records nothing when there are none.
// reporter is empty for a case with no reporter to weigh, a draft's or an anonymous report's, which has the zero
// holds.Reporter. The error is the records'.
func (h *holding) look(ctx context.Context, reporter string, subject cases.Subject, origin Origin) (holds.Report,
	holds.Rules, error) {
	var rules holds.Rules
	if h.rules != nil {
		rules = h.rules()
	}
	if len(rules) == 0 {
		return holds.Report{}, nil, nil
	}
	var report holds.Report
	if reporter != "" {
		since, err := h.records.FirstSeen(ctx, reporter)
		if err != nil {
			return holds.Report{}, nil, err
		}
		standing, err := h.records.HasStanding(ctx, reporter)
		if err != nil {
			return holds.Report{}, nil, err
		}
		report.Reporter = holds.Reporter{ID: h.keyer.Key(limitClass, scopeHolds, reporter).ID, Since: since,
			Attested: origin.AttestedKey == reporter, Standing: standing}
	}
	areas, err := h.records.Areas(ctx, subject)
	if err != nil {
		return holds.Report{}, nil, err
	}
	report.Areas = areas
	return report, rules, nil
}

// decide is the first of rules that holds c, weighed as report says, with the reports remembered before it; the zero
// Rule when none does. When isNew, c has just opened, and it remembers report, for the rules to count later reports
// with.
func (h *holding) decide(report holds.Report, rules holds.Rules, c cases.Case, isNew bool) holds.Rule {
	if len(rules) == 0 {
		return holds.Rule{}
	}
	report.Case = weighedCase(c)
	h.forgetBefore(report.Case.Opened().Add(-longestWindow(rules)))
	rule, isHeld := holds.Decide(report, h.recent, rules)
	if isNew {
		h.recent = append(h.recent, report)
		if len(h.recent) > mostRecent {
			h.recent = h.recent[len(h.recent)-mostRecent:]
		}
	}
	if !isHeld {
		return holds.Rule{}
	}
	return rule
}

// forgetBefore forgets the reports remembered whose cases opened at or before cutoff, which no rule counts any more.
func (h *holding) forgetBefore(cutoff time.Time) {
	forgotten := 0
	for forgotten < len(h.recent) && !h.recent[forgotten].Case.Opened().After(cutoff) {
		forgotten++
	}
	h.recent = h.recent[forgotten:]
}

// longestWindow is the longest of the rules' windows.
func longestWindow(rules holds.Rules) time.Duration {
	var longest time.Duration
	for _, rule := range rules {
		longest = max(longest, rule.Window)
	}
	return longest
}

// weighedCase is c as the holds weigh it, and remember it: its ID, kind, subject, reason and class, and when it
// opened; not its reporter, its evidence or the rest of its trail.
func weighedCase(c cases.Case) cases.Case {
	weighed := cases.Case{ID: c.ID, Kind: c.Kind, Subject: c.Subject, Reason: c.Reason, Class: c.Class}
	if len(c.Trail) > 0 {
		weighed.Trail = []cases.Step{c.Trail[0]}
	}
	return weighed
}
