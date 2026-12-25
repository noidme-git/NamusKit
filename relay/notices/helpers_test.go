package notices_test

import (
	"strings"
	"testing/fstest"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/notices"
)

// The times, IDs and words the notices tests use, made up for them. The ticket number is report-1's, worked out by
// hand from SHA-256 and Crockford's base32, as the kit's vectors give it.
var (
	opened    = time.Date(2026, 12, 24, 10, 0, 0, 0, time.UTC)
	at        = time.Date(2026, 12, 24, 12, 0, 0, 0, time.UTC)
	resolveBy = time.Date(2026, 12, 27, 10, 0, 0, 0, time.UTC)
	listing   = "e1" + strings.Repeat("0", 62)
	digest    = strings.Repeat("0f", 32)
)

const (
	ticket           = "R-HXPY-SYS5-60XV"
	atSeconds        = "1798113600" // at
	dueSeconds       = "1798365600" // resolveBy
	appealWithin     = 30 * 24 * time.Hour
	appealUntil      = "1800705600" // at, and 30 days
	appealRoute      = "https://appeals.example.org/start"
	decisionTemplate = "decision.test"
)

// pass is an author's pass as the tests give it, made up: bytes whose base64url, -_-_cA, differs from their base64,
// +/+/cA==, in its alphabet and its padding both.
var pass = []byte{0xfb, 0xff, 0xbf, 0x70}

// noticeNames are the templates a page gives in each language: one for each notice the package writes.
var noticeNames = []string{"author-removed", "author-held", "author-approved", "reporter-acknowledged",
	"reporter-removed", "reporter-held", "reporter-approved"}

// testTemplate is a notice's template in test words: its language and name, the ticket, and each other field it's
// given, so a test reads from the text which template wrote it and with what.
func testTemplate(language, name string) string {
	return language + " " + name + " {{.Ticket}}" +
		"{{with .Reason}} reason {{.}}{{end}}" +
		`{{if not .Due.IsZero}} due {{.Due.Format "2006-01-02 15:04 MST"}}{{end}}` +
		`{{with .AppealRoute}} appeal until {{$.AppealUntil.Format "2006-01-02 15:04 MST"}} at {{.}}{{end}}`
}

// page is a page's template files in languages, each holding every notice's test template.
func page(languages ...string) fstest.MapFS {
	files := fstest.MapFS{}
	for _, language := range languages {
		for _, name := range noticeNames {
			files[language+"/"+name+".tmpl"] = &fstest.MapFile{Data: []byte(testTemplate(language, name))}
		}
	}
	return files
}

// titles are the test reasons' titles, in test words: spam has them in English and Hindi, and scam in English alone.
var titles = notices.Titles{
	"spam": {"en": "spam words", "hi": "spam words in hi"},
	"scam": {"en": "scam words"},
}

// acknowledged is a report's case about a listing, opened at opened and acknowledged a minute later, which the
// operator promises to decide by resolveBy.
func acknowledged() cases.Case {
	return cases.Case{
		ID:       "report-1",
		Kind:     cases.Report,
		Subject:  cases.Subject{Type: cases.SubjectEvent, Value: listing},
		Reason:   "spam",
		Reporter: "sealed-contact-1",
		Due:      cases.Due{Resolve: resolveBy},
		Trail: []cases.Step{
			{State: cases.Received, At: opened},
			{State: cases.Acknowledged, At: opened.Add(time.Minute)},
		},
	}
}

// received is acknowledged's case before it was acknowledged.
func received() cases.Case {
	c := acknowledged()
	c.Trail = c.Trail[:1]
	return c
}

// held is acknowledged's case once its subject is held.
func held() cases.Case {
	c := acknowledged()
	c.Trail = append(c.Trail, cases.Step{State: cases.Held, At: opened.Add(2 * time.Minute)})
	return c
}
