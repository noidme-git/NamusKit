package notices_test

import (
	"errors"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/notices"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// withAppeals are englishOnly's options with an appeal offered for 30 days, to appealRoute.
func withAppeals() notices.Options {
	options := englishOnly()
	options.AppealWithin, options.AppealRoute = appealWithin, appealRoute
	return options
}

func TestAnAppealOfferedWithoutItsDeadlineOrRouteRefusesToBuild(t *testing.T) {
	tests := []struct {
		name   string
		within time.Duration
		route  string
	}{
		{"a deadline with no route", appealWithin, ""},
		{"a route with no deadline", 0, appealRoute},
		{"a deadline before the decision", -time.Hour, appealRoute},
		{"a route that isn't absolute", appealWithin, "appeals.example.org/start"},
		{"a route that isn't a web link", appealWithin, "mailto:appeals@example.org"},
		{"a route over plain http", appealWithin, "http://appeals.example.org/start"},
		{"a route with no host", appealWithin, "https:///start"},
		{"a route with a user", appealWithin, "https://someone@appeals.example.org/start"},
		{"a route not written as it reads", appealWithin, "https://appeals.example.org/start here"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			options := englishOnly()
			options.AppealWithin, options.AppealRoute = test.within, test.route
			if _, err := notices.New(newPeople().operator, options); !errors.Is(err, notices.ErrAppeal) {
				t.Errorf("got %v, want %v", err, notices.ErrAppeal)
			}
		})
	}
}

func TestADecisionOffersAnAppealToWhomItGoesAgainst(t *testing.T) {
	p := newPeople()
	n := newNotices(t, p, withAppeals())
	author, reporter := p.author.PublicKey(), p.reporter.PublicKey()
	appeal := [][]string{{"appeal", "open"}, {"appeal-until", appealUntil}, {"appeal-route", appealRoute}}
	tests := []struct {
		name    string
		write   writer
		to      notices.Notice
		appeals bool
	}{
		{"an author whose subject was removed", n.AuthorNotice,
			notices.Notice{Case: acknowledged(), Outcome: plans.OutcomeRemoved, Why: "spam", To: author, At: at},
			true},
		{"an author whose subject was approved", n.AuthorNotice,
			notices.Notice{Case: held(), Outcome: plans.OutcomeApproved, To: author, At: at}, false},
		{"a reporter whose report was upheld", n.ReporterUpdate,
			notices.Notice{Case: acknowledged(), Outcome: plans.OutcomeRemoved, Why: "spam", To: reporter, At: at},
			false},
		{"a reporter whose report was turned down", n.ReporterUpdate,
			notices.Notice{Case: held(), Outcome: plans.OutcomeApproved, To: reporter, At: at}, true},
		{"an author whose subject is held, which isn't a decision", n.AuthorNotice,
			notices.Notice{Case: acknowledged(), Outcome: plans.OutcomeHeld, To: author, At: at}, false},
		{"a reporter's acknowledgement", n.ReporterUpdate,
			notices.Notice{Case: received(), To: reporter, At: at}, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			wrap, err := test.write(t.Context(), test.to)
			if err != nil {
				t.Fatal(err)
			}
			opener := p.author
			if test.to.To == reporter {
				opener = p.reporter
			}
			rumor := openedBy(t, opener, p.operator.PublicKey(), wrap)
			tags := rumor.Tags[max(len(rumor.Tags)-len(appeal), 0):]
			if offered := slices.EqualFunc(tags, appeal, slices.Equal); offered != test.appeals {
				t.Errorf("tags %v: an appeal offered %t, want %t, last, with its deadline and route", rumor.Tags,
					offered, test.appeals)
			}
			words := " appeal until 2027-01-23 12:00 UTC at " + appealRoute
			if told := strings.HasSuffix(rumor.Content, words); told != test.appeals {
				t.Errorf("text %q: the appeal's words given %t, want %t", rumor.Content, told, test.appeals)
			}
		})
	}
}

func TestAnAppealThatWouldEndAfterTheLastTimeAnEventGivesIsRefused(t *testing.T) {
	p := newPeople()
	n := newNotices(t, p, withAppeals())
	_, err := n.AuthorNotice(t.Context(), notices.Notice{Case: acknowledged(), Outcome: plans.OutcomeRemoved,
		Why: "spam", To: p.author.PublicKey(), At: time.Unix(1<<53-1, 0)})
	if !errors.Is(err, notices.ErrTime) {
		t.Errorf("got %v, want %v: its appeal-until would be later than an event can give", err, notices.ErrTime)
	}
	if calls := p.calls.List(); len(calls) != 0 {
		t.Errorf("the operator's mailbox took %v for a notice it should refuse", calls)
	}
}
