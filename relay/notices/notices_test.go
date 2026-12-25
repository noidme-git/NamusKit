package notices_test

import (
	"context"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/notices"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// writer is one of the two kinds of notice: Notices.AuthorNotice or Notices.ReporterUpdate.
type writer func(context.Context, notices.Notice) (nostr.Event, error)

// people are the test's mailboxes: the operator's, which writes the notices, and those of the author and the
// reporter, which open them.
type people struct {
	operator, author, reporter *contracttest.Mailbox
	calls                      *contracttest.Calls
}

// newPeople makes the test's mailboxes, the operator's recording its calls.
func newPeople() people {
	calls := &contracttest.Calls{}
	return people{
		operator: testMailbox("operator", calls),
		author:   testMailbox("author", nil),
		reporter: testMailbox("reporter", nil),
		calls:    calls,
	}
}

// testMailbox is the mailbox of the key seed works out, recording its calls in calls when it isn't nil, which
// dates each seal and wrap it makes up to wrap's default spread before at, the moment the tests decide.
func testMailbox(seed string, calls *contracttest.Calls) *contracttest.Mailbox {
	return contracttest.NewMailbox(seed, calls, func() time.Time { return at }, wrap.Options{})
}

// newNotices makes notices from the operator's mailbox with options, failing the test when New refuses them.
func newNotices(t *testing.T, p people, options notices.Options) *notices.Notices {
	t.Helper()
	n, err := notices.New(p.operator, options)
	if err != nil {
		t.Fatal(err)
	}
	return n
}

// englishOnly are options for a page in English alone, which offers no appeal.
func englishOnly() notices.Options {
	return notices.Options{Templates: page("en"), Fallback: []string{"en"}, Titles: titles}
}

// withDecisionTemplate are englishOnly's options, with name as the page's decision template.
func withDecisionTemplate(name string) notices.Options {
	options := englishOnly()
	options.DecisionTemplate = name
	return options
}

// openedBy is the rumor in wrap, as to opens it; it fails the test unless the wrap opens, and the operator's key
// sealed it and wrote it.
func openedBy(t *testing.T, to *contracttest.Mailbox, operator string, wrap nostr.Event) nostr.Event {
	t.Helper()
	opened, err := to.Unwrap(t.Context(), wrap)
	if err != nil {
		t.Fatal(err)
	}
	if opened.Seal.PubKey != operator || opened.Rumor.PubKey != operator {
		t.Fatalf("sealed by %s, written by %s; want the operator's key, %s", opened.Seal.PubKey,
			opened.Rumor.PubKey, operator)
	}
	return opened.Rumor
}

func TestNewRefusals(t *testing.T) {
	operator := newPeople().operator
	tests := []struct {
		name    string
		mailbox contract.Mailbox
		options notices.Options
		want    error
	}{
		{"no mailbox", nil, englishOnly(), notices.ErrOptions},
		{"no template files", operator, notices.Options{Fallback: []string{"en"}}, notices.ErrOptions},
		{"no fallback language", operator, notices.Options{Templates: page("en", "hi")}, notices.ErrFallback},
		{"a fallback language the files don't have", operator,
			notices.Options{Templates: page("en", "hi"), Fallback: []string{"en", "fr"}}, notices.ErrFallback},
		{"a fallback language given twice", operator,
			notices.Options{Templates: page("en", "hi"), Fallback: []string{"en", "en"}}, notices.ErrFallback},
		{"a decision template that isn't a name", operator, withDecisionTemplate("decision test"), notices.ErrPush},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := notices.New(test.mailbox, test.options); !errors.Is(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}

func TestNoticeTagsForEachOutcome(t *testing.T) {
	p := newPeople()
	n := newNotices(t, p, englishOnly())
	author, reporter := p.author.PublicKey(), p.reporter.PublicKey()
	tests := []struct {
		name   string
		write  writer
		to     *contracttest.Mailbox
		notice notices.Notice
		text   string
		tags   [][]string
	}{
		{"an author told of a removal: why, by the reason's ID and title", n.AuthorNotice, p.author,
			notices.Notice{Case: acknowledged(), Outcome: plans.OutcomeRemoved, Why: "spam", To: author, At: at},
			"en author-removed " + ticket + " reason spam words",
			[][]string{{"p", author}, {"ticket", ticket}, {"state", "decided"}, {"outcome", "removed"},
				{"decided", atSeconds}, {"reason", "spam", "spam words"}}},
		{"an author told of a hold, which isn't a decision yet", n.AuthorNotice, p.author,
			notices.Notice{Case: acknowledged(), Outcome: plans.OutcomeHeld, Why: "spam", To: author, At: at},
			"en author-held " + ticket + " due 2026-12-27 10:00 UTC",
			[][]string{{"p", author}, {"ticket", ticket}, {"state", "acknowledged"}, {"due", dueSeconds}}},
		{"an author told of an approval, which gives no reason", n.AuthorNotice, p.author,
			notices.Notice{Case: held(), Outcome: plans.OutcomeApproved, Why: "spam", To: author, At: at},
			"en author-approved " + ticket,
			[][]string{{"p", author}, {"ticket", ticket}, {"state", "decided"}, {"outcome", "approved"},
				{"decided", atSeconds}}},
		{"a reporter's acknowledgement, with the due time and the record's digest", n.ReporterUpdate, p.reporter,
			notices.Notice{Case: received(), To: reporter, Digest: digest, At: at},
			"en reporter-acknowledged " + ticket + " due 2026-12-27 10:00 UTC",
			[][]string{{"p", reporter}, {"ticket", ticket}, {"state", "acknowledged"}, {"due", dueSeconds},
				{"digest", digest}}},
		{"a reporter told of a removal", n.ReporterUpdate, p.reporter,
			notices.Notice{Case: acknowledged(), Outcome: plans.OutcomeRemoved, Why: "spam", To: reporter, At: at},
			"en reporter-removed " + ticket + " reason spam words",
			[][]string{{"p", reporter}, {"ticket", ticket}, {"state", "decided"}, {"outcome", "removed"},
				{"decided", atSeconds}, {"reason", "spam", "spam words"}}},
		{"a reporter told of a hold", n.ReporterUpdate, p.reporter,
			notices.Notice{Case: acknowledged(), Outcome: plans.OutcomeHeld, Why: "spam", To: reporter, At: at},
			"en reporter-held " + ticket + " due 2026-12-27 10:00 UTC",
			[][]string{{"p", reporter}, {"ticket", ticket}, {"state", "acknowledged"}, {"due", dueSeconds}}},
		{"a reporter told of an approval", n.ReporterUpdate, p.reporter,
			notices.Notice{Case: held(), Outcome: plans.OutcomeApproved, Why: "spam", To: reporter, At: at},
			"en reporter-approved " + ticket,
			[][]string{{"p", reporter}, {"ticket", ticket}, {"state", "decided"}, {"outcome", "approved"},
				{"decided", atSeconds}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			wrap, err := test.write(t.Context(), test.notice)
			if err != nil {
				t.Fatal(err)
			}
			if wrap.Kind != 1059 || !slices.Equal(wrap.TagValues("p"), []string{test.notice.To}) {
				t.Errorf("wrap: kind %d to %v; want a gift wrap to %s", wrap.Kind, wrap.TagValues("p"), test.notice.To)
			}
			rumor := openedBy(t, test.to, p.operator.PublicKey(), wrap)
			if rumor.Kind != 14 || rumor.CreatedAt != at.Unix() {
				t.Errorf("rumor: kind %d at %d; want a private chat message (14) at %d", rumor.Kind, rumor.CreatedAt,
					at.Unix())
			}
			if rumor.Content != test.text {
				t.Errorf("text %q\nwant %q", rumor.Content, test.text)
			}
			if !slices.EqualFunc(rumor.Tags, test.tags, slices.Equal) {
				t.Errorf("tags %v\nwant %v", rumor.Tags, test.tags)
			}
		})
	}
}

func TestNoticeRefusals(t *testing.T) {
	p := newPeople()
	n := newNotices(t, p, englishOnly())
	author, reporter := p.author.PublicKey(), p.reporter.PublicKey()
	removal := func(change func(*notices.Notice)) notices.Notice {
		notice := notices.Notice{Case: acknowledged(), Outcome: plans.OutcomeRemoved, Why: "spam", To: author, At: at}
		change(&notice)
		return notice
	}
	tests := []struct {
		name   string
		write  writer
		notice notices.Notice
		want   error
	}{
		{"an author's notice that tells no outcome", n.AuthorNotice,
			removal(func(n *notices.Notice) { n.Outcome = "" }), notices.ErrOutcome},
		{"an outcome no notice tells", n.ReporterUpdate,
			removal(func(n *notices.Notice) { n.Outcome = "rejected"; n.To = reporter }), notices.ErrOutcome},
		{"a digest on an author's notice, which would tell them about the report", n.AuthorNotice,
			removal(func(n *notices.Notice) { n.Digest = digest }), notices.ErrDigest},
		{"a digest that isn't 64 lowercase hex digits", n.ReporterUpdate,
			notices.Notice{Case: received(), To: reporter, Digest: "0F0F", At: at}, notices.ErrDigest},
		{"a recipient that isn't a key", n.AuthorNotice,
			removal(func(n *notices.Notice) { n.To = "author" }), notices.ErrRecipient},
		{"a case with no ID", n.AuthorNotice,
			removal(func(n *notices.Notice) { n.Case.ID = "" }), notices.ErrCase},
		{"a case with no trail", n.AuthorNotice,
			removal(func(n *notices.Notice) { n.Case.Trail = nil }), notices.ErrCase},
		{"a decision on a case not yet acknowledged", n.AuthorNotice,
			removal(func(n *notices.Notice) { n.Case = received() }), notices.ErrMove},
		{"an acknowledgement of a case already held", n.ReporterUpdate,
			notices.Notice{Case: held(), To: reporter, At: at}, notices.ErrMove},
		{"a removal with no reason", n.AuthorNotice,
			removal(func(n *notices.Notice) { n.Why = "" }), notices.ErrReason},
		{"a removal whose reason has no title", n.AuthorNotice,
			removal(func(n *notices.Notice) { n.Why = "other" }), notices.ErrReason},
		{"a notice with no time", n.AuthorNotice,
			removal(func(n *notices.Notice) { n.At = time.Time{} }), notices.ErrTime},
		{"a notice dated before 1970", n.AuthorNotice,
			removal(func(n *notices.Notice) { n.At = time.Unix(-1, 0) }), notices.ErrTime},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := test.write(t.Context(), test.notice); !errors.Is(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
	if calls := p.calls.List(); len(calls) != 0 {
		t.Errorf("the operator's mailbox took %v for notices it should refuse", calls)
	}
}

func TestNoticeOfACaseHeldAgainOnAppeal(t *testing.T) {
	p := newPeople()
	n := newNotices(t, p, englishOnly())
	appealed := held()
	for _, state := range []cases.State{cases.Decided, cases.Reviewing} {
		var err error
		if appealed, err = appealed.Move(state, opened.Add(time.Hour)); err != nil {
			t.Fatal(err)
		}
	}
	wrap, err := n.AuthorNotice(t.Context(), notices.Notice{Case: appealed, Outcome: plans.OutcomeHeld,
		Why: "spam", To: p.author.PublicKey(), At: at})
	if err != nil {
		t.Fatal(err)
	}
	rumor := openedBy(t, p.author, p.operator.PublicKey(), wrap)
	want := [][]string{{"p", p.author.PublicKey()}, {"ticket", ticket}, {"state", "appealed"}}
	if !slices.EqualFunc(rumor.Tags, want, slices.Equal) {
		t.Errorf("tags %v\nwant %v: a hold after a decision is appealed, and its first promise is behind it",
			rumor.Tags, want)
	}
}
