package notices_test

import (
	"errors"
	"slices"
	"testing"
	"testing/fstest"
	"time"

	"github.com/noidme-git/NamusKit/relay/notices"
	"github.com/noidme-git/NamusKit/relay/plans"
)

func TestANoticeGoesInTheSubjectsLanguageElseTheFallbacks(t *testing.T) {
	removedIn := func(language string) string {
		return language + " author-removed " + ticket + " reason " + titles["spam"][language]
	}
	tests := []struct {
		name     string
		fallback []string
		language string
		text     string
		title    string
	}{
		{"the subject's language", []string{"en", "hi"}, "hi", removedIn("hi"), "spam words in hi"},
		{"the subject's language, written in capitals", []string{"en", "hi"}, "HI", removedIn("hi"),
			"spam words in hi"},
		{"a region of the subject's language", []string{"en", "hi"}, "hi-IN", removedIn("hi"), "spam words in hi"},
		{"a region, joined by an underscore", []string{"en", "hi"}, "hi_IN", removedIn("hi"), "spam words in hi"},
		{"no language: both, in the fallback's order", []string{"en", "hi"}, "",
			removedIn("en") + "\n\n" + removedIn("hi"), "spam words"},
		{"a language the page doesn't have: both", []string{"en", "hi"}, "fr",
			removedIn("en") + "\n\n" + removedIn("hi"), "spam words"},
		{"a tag that isn't one: both", []string{"en", "hi"}, "hi IN", removedIn("en") + "\n\n" + removedIn("hi"),
			"spam words"},
		{"a language the page doesn't have, and one fallback", []string{"hi"}, "fr", removedIn("hi"),
			"spam words in hi"},
		{"the fallback's order, which the files don't give", []string{"hi", "en"}, "",
			removedIn("hi") + "\n\n" + removedIn("en"), "spam words in hi"},
		{"a fallback written in capitals", []string{"EN", "hi"}, "", removedIn("en") + "\n\n" + removedIn("hi"),
			"spam words"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			p := newPeople()
			n := newNotices(t, p, notices.Options{Templates: page("en", "hi"), Fallback: test.fallback, Titles: titles})
			wrap, err := n.AuthorNotice(t.Context(), notices.Notice{Case: acknowledged(),
				Outcome: plans.OutcomeRemoved, Why: "spam", To: p.author.PublicKey(), Language: test.language, At: at})
			if err != nil {
				t.Fatal(err)
			}
			rumor := openedBy(t, p.author, p.operator.PublicKey(), wrap)
			if rumor.Content != test.text {
				t.Errorf("text %q\nwant %q", rumor.Content, test.text)
			}
			reason := []string{"reason", "spam", test.title}
			if !slices.ContainsFunc(rumor.Tags, func(tag []string) bool { return slices.Equal(tag, reason) }) {
				t.Errorf("tags %v: want %v, the title in the notice's first language", rumor.Tags, reason)
			}
		})
	}
}

func TestANoticeFindsALanguageByItsFirstParts(t *testing.T) {
	p := newPeople()
	n := newNotices(t, p, notices.Options{Templates: page("en", "zh-Hans"), Fallback: []string{"en"}})
	for _, language := range []string{"zh-Hans", "zh-Hans-CN", "zh-hans-x-private"} {
		wrap, err := n.AuthorNotice(t.Context(), notices.Notice{Case: held(), Outcome: plans.OutcomeApproved,
			To: p.author.PublicKey(), Language: language, At: at})
		if err != nil {
			t.Fatal(err)
		}
		want := "zh-Hans author-approved " + ticket
		if rumor := openedBy(t, p.author, p.operator.PublicKey(), wrap); rumor.Content != want {
			t.Errorf("%s: text %q, want %q", language, rumor.Content, want)
		}
	}
}

func TestARemovalNeedsItsReasonsTitleInEveryLanguageItsWrittenIn(t *testing.T) {
	p := newPeople()
	n := newNotices(t, p, notices.Options{Templates: page("en", "hi"), Fallback: []string{"en", "hi"},
		Titles: titles})
	for _, language := range []string{"hi", ""} {
		_, err := n.AuthorNotice(t.Context(), notices.Notice{Case: acknowledged(), Outcome: plans.OutcomeRemoved,
			Why: "scam", To: p.author.PublicKey(), Language: language, At: at})
		if !errors.Is(err, notices.ErrReason) {
			t.Errorf("language %q: got %v, want %v: scam has no title in hi", language, err, notices.ErrReason)
		}
	}
	if calls := p.calls.List(); len(calls) != 0 {
		t.Errorf("the operator's mailbox took %v for notices it should refuse", calls)
	}
}

func TestANoticesTimesAreWrittenInThePagesZone(t *testing.T) {
	p := newPeople()
	options := withAppeals()
	options.Zone = time.FixedZone("IST", 5*3600+1800)
	n := newNotices(t, p, options)
	reporter := p.reporter.PublicKey()
	tests := []struct {
		name   string
		notice notices.Notice
		text   string
	}{
		{"a due time", notices.Notice{Case: received(), To: reporter, At: at},
			"en reporter-acknowledged " + ticket + " due 2026-12-27 15:30 IST"},
		{"an appeal's deadline", notices.Notice{Case: held(), Outcome: plans.OutcomeApproved, To: reporter, At: at},
			"en reporter-approved " + ticket + " appeal until 2027-01-23 17:30 IST at " + appealRoute},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			wrap, err := n.ReporterUpdate(t.Context(), test.notice)
			if err != nil {
				t.Fatal(err)
			}
			if rumor := openedBy(t, p.reporter, p.operator.PublicKey(), wrap); rumor.Content != test.text {
				t.Errorf("text %q\nwant %q", rumor.Content, test.text)
			}
		})
	}
}

func TestNoticesKeepTheirOwnCopyOfTheirOptions(t *testing.T) {
	p := newPeople()
	options := notices.Options{Templates: page("en", "hi"), Fallback: []string{"en"},
		Titles: notices.Titles{"spam": {"en": "spam words"}}}
	n := newNotices(t, p, options)
	options.Fallback[0] = "hi"
	options.Titles["spam"]["en"] = "other words"
	wrap, err := n.AuthorNotice(t.Context(), notices.Notice{Case: acknowledged(), Outcome: plans.OutcomeRemoved,
		Why: "spam", To: p.author.PublicKey(), At: at})
	if err != nil {
		t.Fatal(err)
	}
	want := "en author-removed " + ticket + " reason spam words"
	if rumor := openedBy(t, p.author, p.operator.PublicKey(), wrap); rumor.Content != want {
		t.Errorf("text %q, want %q: changing the options after New changes no notice", rumor.Content, want)
	}
}

func TestNewRefusesTemplateFilesItCantWriteEveryNoticeWith(t *testing.T) {
	without := func(file string) fstest.MapFS {
		files := page("en", "hi")
		delete(files, file)
		return files
	}
	with := func(file, text string) fstest.MapFS {
		files := page("en", "hi")
		files[file] = &fstest.MapFile{Data: []byte(text)}
		return files
	}
	tests := []struct {
		name  string
		files fstest.MapFS
	}{
		{"no languages", fstest.MapFS{}},
		{"a language without a notice's template", without("hi/reporter-held.tmpl")},
		{"a file that is no notice's template", with("en/author-remove.tmpl", "en")},
		{"a folder in a language's folder", with("en/drafts/author-held.tmpl", "en")},
		{"a template that doesn't parse", with("hi/author-held.tmpl", "{{.Ticket")},
		{"a template that writes a field notices don't give", with("en/author-held.tmpl", "words {{.Name}}")},
		{"a template that writes a field only when it's given", with("en/author-held.tmpl",
			"words{{if .Reason}} {{.Reason.Title}}{{end}}")},
		{"a template that writes a field notices don't give only when another is empty", with("en/author-held.tmpl",
			"words{{if not .Reason}} {{.Name}}{{end}}")},
		{"a template that writes nothing", with("en/author-held.tmpl", "")},
		{"a template that writes nothing but its fields", with("en/author-held.tmpl", "{{.Reason}} ")},
		{"a template that isn't UTF-8", with("en/author-held.tmpl", "words \xff")},
		{"a file beside the language folders", with("notes.txt", "words")},
		{"a folder that isn't named by a language tag", page("en", "hi", "en us")},
		{"one language in two folders", page("en", "hi", "EN")},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			options := notices.Options{Templates: test.files, Fallback: []string{"en"}, Titles: titles}
			if _, err := notices.New(newPeople().operator, options); !errors.Is(err, notices.ErrTemplates) {
				t.Errorf("got %v, want %v", err, notices.ErrTemplates)
			}
		})
	}
	t.Run("hidden files beside the templates", func(t *testing.T) {
		files := with(".DS_Store", "")
		files["en/.notes"] = &fstest.MapFile{Data: []byte("words")}
		options := notices.Options{Templates: files, Fallback: []string{"en"}}
		if _, err := notices.New(newPeople().operator, options); err != nil {
			t.Errorf("got %v: a hidden file is no template, and is passed over", err)
		}
	})
}
