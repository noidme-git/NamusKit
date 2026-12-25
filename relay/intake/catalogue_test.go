package intake_test

import (
	"errors"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// goldenDocument is a catalogue's document with every field the format has, its words in English and Hindi. JSON's
// escapes write the Hindi.
const goldenDocument = `{
  "v": 1,
  "version": 3,
  "issuedDate": 1800000000,
  "languages": ["en", "hi"],
  "reasons": [
    {"id": "child-safety", "title": {"en": "A child is at risk", "hi": "\u0916\u0924\u0930\u093e"},
     "subjects": ["person", "item", "message", "media"], "clockID": "urgent", "requiresDetails": true,
     "isPinned": true},
    {"id": "scam", "title": {"en": "Scam or fraud", "hi": "\u0927\u094b\u0916\u093e"},
     "summary": {"en": "Asking for money or details under false pretences"},
     "subjects": ["message", "item", "item"], "clockID": "standard", "asks": ["links", "evidence"]},
    {"id": "copyright", "title": {"en": "Someone else's work", "hi": "\u0915\u093e\u092e"},
     "subjects": ["item", "media"], "clockID": "standard", "asks": ["contact", "onBehalf"],
     "group": {"en": "Rights", "hi": "\u0905\u0927\u093f\u0915\u093e\u0930"}, "extras": {"category": "rights"}},
    {"id": "other", "title": {"en": "Something else", "hi": "\u0915\u0941\u091b \u0914\u0930"},
     "subjects": ["person", "item", "message", "media"], "requiresDetails": true, "isAnonymous": true}
  ],
  "clocks": [
    {"id": "urgent", "acknowledgeWithin": 3600, "resolveWithin": 86400},
    {"id": "standard", "acknowledgeWithin": 86400, "resolveWithin": 1296000}
  ],
  "contact": {"title": {"en": "Complaints officer"}, "name": "Complaints desk", "email": "complaints@example.com",
    "url": "https://example.com/complaints"},
  "appealRoute": "https://example.org/appeals"
}`

// changed is goldenDocument with old replaced by new, which it must hold.
func changed(t *testing.T, old, new string) string {
	t.Helper()
	if !strings.Contains(goldenDocument, old) {
		t.Fatalf("the document holds no %q", old)
	}
	return strings.Replace(goldenDocument, old, new, 1)
}

// small is a document of one reason, spam for items, with fields of its own after it.
func small(fields string) string {
	return `{"v": 1, "version": 1, "issuedDate": 1800000000, "languages": ["en"],` + fields + `}`
}

// spam is the spam reason, with fields of its own.
func spam(fields string) string {
	return `"reasons": [{"id": "spam", "title": {"en": "Spam"}, "subjects": ["item"]` + fields + `}]`
}

// family is n family emoji, each four people joined by zero-width joiners: n characters of seven code points each.
func family(n int) string {
	return strings.Repeat("\U0001F469\u200d\U0001F469\u200d\U0001F467\u200d\U0001F466", n)
}

// repeated lists n copies of what one makes of each number from 1, joined by commas.
func repeated(n int, one func(i string) string) string {
	parts := make([]string, n)
	for i := range parts {
		parts[i] = one(strconv.Itoa(i + 1))
	}
	return strings.Join(parts, ", ")
}

// titled lists one reason, spam for items, with title as its English title.
func titled(title string) string {
	return `"reasons": [{"id": "spam", "title": {"en": "` + title + `"}, "subjects": ["item"]}]`
}

// reasons lists n reasons for items, r1 to rn.
func reasons(n int) string {
	return `"reasons": [` + repeated(n, func(i string) string {
		return `{"id": "r` + i + `", "title": {"en": "R"}, "subjects": ["item"]}`
	}) + `]`
}

// clocks lists n clocks, c1 to cn, which promise nothing, after a field before them.
func clocks(n int) string {
	return `, "clocks": [` + repeated(n, func(i string) string { return `{"id": "c` + i + `"}` }) + `]`
}

func TestParseCatalogueReadsEveryField(t *testing.T) {
	got, err := intake.ParseCatalogue([]byte(goldenDocument), intake.CatalogueOptions{Languages: []string{"en"}})
	if err != nil {
		t.Fatal(err)
	}
	every := []intake.SubjectKind{intake.Person, intake.Item, intake.Message, intake.Media}
	want := intake.Catalogue{
		Version:  3,
		Issued:   time.Unix(1_800_000_000, 0).UTC(),
		Language: "en",
		Reasons: []intake.Reason{
			{ID: "child-safety", Title: "A child is at risk", Subjects: every, ClockID: "urgent", RequiresDetails: true,
				Pinned: true},
			{ID: "scam", Title: "Scam or fraud", Summary: "Asking for money or details under false pretences",
				Subjects: []intake.SubjectKind{intake.Item, intake.Message}, ClockID: "standard",
				Asks: []intake.Ask{intake.AskLinks, intake.AskEvidence}},
			{ID: "copyright", Title: "Someone else's work", Subjects: []intake.SubjectKind{intake.Item, intake.Media},
				ClockID: "standard", Asks: []intake.Ask{intake.AskOnBehalf, intake.AskContact}, Group: "Rights",
				Extras: map[string]string{"category": "rights"}},
			{ID: "other", Title: "Something else", Subjects: every, RequiresDetails: true, Anonymous: true},
		},
		Clocks: []intake.Clock{
			{ID: "urgent", AcknowledgeWithin: time.Hour, ResolveWithin: 24 * time.Hour},
			{ID: "standard", AcknowledgeWithin: 24 * time.Hour, ResolveWithin: 15 * 24 * time.Hour},
		},
		Contact: &intake.Contact{Title: "Complaints officer", Name: "Complaints desk",
			Email: "complaints@example.com", URL: "https://example.com/complaints"},
		AppealRoute: "https://example.org/appeals",
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got  %+v\nwant %+v", got, want)
	}
}

func TestParseCatalogueReadsWordsInTheLanguagePicked(t *testing.T) {
	got, err := intake.ParseCatalogue([]byte(goldenDocument), intake.CatalogueOptions{Languages: []string{"hi"}})
	if err != nil {
		t.Fatal(err)
	}
	scam, _ := got.Reason("scam")
	copyright, _ := got.Reason("copyright")
	if got.Language != "hi" || scam.Title != "\u0927\u094b\u0916\u093e" ||
		copyright.Group != "\u0905\u0927\u093f\u0915\u093e\u0930" {
		t.Errorf("language %q, titles %q, %q; want hi's", got.Language, scam.Title, copyright.Group)
	}
	if scam.Summary != "Asking for money or details under false pretences" || got.Contact.Title != "Complaints officer" {
		t.Errorf("summary %q, contact %q; want the first language's, which alone gives them", scam.Summary,
			got.Contact.Title)
	}
}

func TestParseCataloguePicksALanguage(t *testing.T) {
	tests := []struct {
		name      string
		offered   []string
		preferred []string
		want      string
	}{
		{"none preferred takes the first", []string{"en", "hi"}, nil, "en"},
		{"by region", []string{"en", "hi"}, []string{"hi-IN"}, "hi"},
		{"ignoring the case of its letters", []string{"en", "hi"}, []string{"HI"}, "hi"},
		{"an underscore as a hyphen", []string{"en", "hi"}, []string{"hi_IN"}, "hi"},
		{"the first preferred that's offered", []string{"en", "hi"}, []string{"ta", "hi", "en"}, "hi"},
		{"none offered takes the first", []string{"en", "hi"}, []string{"ta"}, "en"},
		{"the whole tag before a near one", []string{"pt-PT", "pt-BR"}, []string{"pt-BR"}, "pt-BR"},
		{"a near one by its first part", []string{"pt-PT", "pt-BR"}, []string{"pt"}, "pt-PT"},
		{"the script kept", []string{"en", "zh-Hant", "zh-Hans"}, []string{"zh-Hans-CN"}, "zh-Hans"},
		{"the other script kept", []string{"en", "zh-Hant", "zh-Hans"}, []string{"zh-Hant-TW"}, "zh-Hant"},
		{"a private use dropped", []string{"en", "zh-Hant", "zh-Hans"}, []string{"zh-Hans-CN-x-home"}, "zh-Hans"},
		{"the most parts shared", []string{"en", "zh-Hant-TW", "zh-Hans-SG"}, []string{"zh-Hans-CN"}, "zh-Hans-SG"},
		{"the case of ASCII letters only", []string{"en", "ko"}, []string{"\u212AO"}, "en"},
		{"a hyphen a mark joins isn't one", []string{"en", "hi"}, []string{"hi-\u0301IN"}, "en"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			languages, words := make([]string, len(test.offered)), make([]string, len(test.offered))
			for index, tag := range test.offered {
				languages[index], words[index] = strconv.Quote(tag), strconv.Quote(tag)+": "+strconv.Quote(tag)
			}
			document := `{"v": 1, "version": 1, "issuedDate": 0, "languages": [` + strings.Join(languages, ", ") +
				`], "reasons": [{"id": "spam", "title": {` + strings.Join(words, ", ") + `}, "subjects": ["item"]}]}`
			testkit.CheckSeeds(t, "FuzzParseCatalogue", []byte(document))
			got, err := intake.ParseCatalogue([]byte(document), intake.CatalogueOptions{Languages: test.preferred})
			if err != nil {
				t.Fatal(err)
			}
			if got.Language != test.want || got.Reasons[0].Title != test.want {
				t.Errorf("language %q, title %q; want %q", got.Language, got.Reasons[0].Title, test.want)
			}
		})
	}
}

func TestParseCatalogueRefuses(t *testing.T) {
	tests := []struct {
		name     string
		document string
		options  intake.CatalogueOptions
		want     strict.Error
	}{
		{name: "not UTF-8", document: `{"v": 1, "x": "` + "\xff" + `"}`,
			want: strict.Error{Path: "$", Problem: intake.NotUTF8}},
		{name: "not an object", document: `[{"v": 1}]`,
			want: strict.Error{Path: "$", Problem: strict.WrongType}},
		{name: "no format", document: changed(t, `"v": 1,`, ""),
			want: strict.Error{Path: "$", Problem: strict.MissingVersion}},
		{name: "a format as text", document: changed(t, `"v": 1`, `"v": "1"`),
			want: strict.Error{Path: "$.v", Problem: strict.WrongType}},
		{name: "a fraction of a format", document: changed(t, `"v": 1`, `"v": 1.5`),
			want: strict.Error{Path: "$.v", Problem: strict.BadNumber}},
		{name: "an older format", document: changed(t, `"v": 1`, `"v": 0`),
			want: strict.Error{Path: "$.v", Problem: intake.UnsupportedVersion}},
		{name: "a newer format", document: changed(t, `"v": 1`, `"v": 2`),
			want: strict.Error{Path: "$.v", Problem: intake.UnsupportedVersion}},
		{name: "no version", document: changed(t, `"version": 3,`, ""),
			want: strict.Error{Path: "$.version", Problem: intake.NoValue}},
		{name: "a fraction of a version", document: changed(t, `"version": 3`, `"version": 3.5`),
			want: strict.Error{Path: "$.version", Problem: strict.BadNumber}},
		{name: "a date as text", document: changed(t, `1800000000`, `"2027-01-15"`),
			want: strict.Error{Path: "$.issuedDate", Problem: strict.WrongType}},
		{name: "a date before 1970", document: changed(t, `1800000000`, `-1`),
			want: strict.Error{Path: "$.issuedDate", Problem: cases.BadTime}},
		{name: "no languages", document: changed(t, `"languages": ["en", "hi"],`, ""),
			want: strict.Error{Path: "$.languages", Problem: intake.NoValue}},
		{name: "no language", document: changed(t, `["en", "hi"]`, `[]`),
			want: strict.Error{Path: "$.languages", Problem: intake.NoLanguage}},
		{name: "a language given twice", document: changed(t, `["en", "hi"]`, `["en", "hi", "EN"]`),
			want: strict.Error{Path: "$.languages[2]", Problem: intake.RepeatedLanguage}},
		{name: "a language with an underscore", document: changed(t, `["en", "hi"]`, `["en", "hi_IN"]`),
			want: strict.Error{Path: "$.languages[1]", Problem: intake.BadLanguage}},
		{name: "a language with an accent", document: changed(t, `["en", "hi"]`, `["en", "h\u00ef"]`),
			want: strict.Error{Path: "$.languages[1]", Problem: intake.BadLanguage}},
		{name: "a language with an empty part", document: changed(t, `["en", "hi"]`, `["en", "hi--IN"]`),
			want: strict.Error{Path: "$.languages[1]", Problem: intake.BadLanguage}},
		{name: "a language part too long", document: changed(t, `["en", "hi"]`, `["en", "hi-abcdefghi"]`),
			want: strict.Error{Path: "$.languages[1]", Problem: intake.BadLanguage}},
		{name: "a title as text",
			document: changed(t, `{"en": "Scam or fraud", "hi": "\u0927\u094b\u0916\u093e"}`, `"Scam or fraud"`),
			want:     strict.Error{Path: "$.reasons[1].title", Problem: strict.WrongType}},
		{name: "a title without the first language", document: changed(t, `"en": "Scam or fraud", `, ""),
			want: strict.Error{Path: "$.reasons[1].title", Problem: intake.NoFirstLanguage}},
		{name: "a title's word as a number", document: changed(t, `"hi": "\u0927\u094b\u0916\u093e"`, `"hi": 7`),
			want: strict.Error{Path: "$.reasons[1].title.hi", Problem: strict.WrongType}},
		{name: "a kind of subject it doesn't know",
			document: changed(t, `["message", "item", "item"]`, `["item", "video"]`),
			want:     strict.Error{Path: "$.reasons[1].subjects[1]", Problem: intake.UnknownSubjectKind}},
		{name: "an ask it doesn't know", document: changed(t, `["links", "evidence"]`, `["links", "photo"]`),
			want: strict.Error{Path: "$.reasons[1].asks[1]", Problem: intake.UnknownAsk}},
		{name: "a flag as text",
			document: changed(t, `"requiresDetails": true, "isAnonymous"`, `"requiresDetails": "yes", "isAnonymous"`),
			want:     strict.Error{Path: "$.reasons[3].requiresDetails", Problem: strict.WrongType}},
		{name: "a summary given as null",
			document: changed(t, `"summary": {"en": "Asking for money or details under false pretences"}`, `"summary": null`),
			want:     strict.Error{Path: "$.reasons[1].summary", Problem: strict.WrongType}},
		{name: "extras with a number", document: changed(t, `{"category": "rights"}`, `{"category": 7}`),
			want: strict.Error{Path: "$.reasons[2].extras.category", Problem: strict.WrongType}},
		{name: "a relative link", document: changed(t, `"https://example.org/appeals"`, `"appeals"`),
			want: strict.Error{Path: "$.appealRoute", Problem: intake.NotALink}},
		{name: "an ID longer than 128 bytes",
			document: changed(t, `"id": "scam"`, `"id": "`+strings.Repeat("a", 129)+`"`),
			want:     strict.Error{Path: "$.reasons[1].id", Problem: cases.BadIdentifier}},
		{name: "an empty ID", document: changed(t, `"id": "scam"`, `"id": ""`),
			want: strict.Error{Path: "$.reasons[1].id", Problem: cases.BadIdentifier}},
		{name: "a clock's time as text",
			document: changed(t, `"acknowledgeWithin": 3600`, `"acknowledgeWithin": "3600"`),
			want:     strict.Error{Path: "$.clocks[0].acknowledgeWithin", Problem: strict.WrongType}},
		{name: "a fraction of a second",
			document: changed(t, `"acknowledgeWithin": 3600`, `"acknowledgeWithin": 3600.5`),
			want:     strict.Error{Path: "$.clocks[0].acknowledgeWithin", Problem: strict.BadNumber}},
		{name: "a reason given twice", document: small(strings.ReplaceAll(reasons(2), `"r2"`, `"r1"`)),
			want: strict.Error{Path: "$.reasons[1].id", Problem: intake.RepeatedID}},
		{name: "a clock the catalogue doesn't give", document: small(spam(`, "clockID": "missing"`)),
			want: strict.Error{Path: "$.reasons[0].clockID", Problem: intake.UnknownClock}},
		{name: "a pinned reason in a group", document: small(spam(`, "isPinned": true, "group": {"en": "Other"}`)),
			want: strict.Error{Path: "$.reasons[0]", Problem: intake.PinnedInGroup}},
		{name: "an anonymous reason that asks for a contact",
			document: small(spam(`, "isAnonymous": true, "asks": ["contact"]`)),
			want:     strict.Error{Path: "$.reasons[0]", Problem: intake.AnonymousContact}},
		{name: "a blank title", document: small(titled(` \n `)),
			want: strict.Error{Path: "$.reasons[0].title", Problem: intake.Blank}},
		{name: "a clock that promises no time",
			document: small(spam(`, "clockID": "now"`) + `, "clocks": [{"id": "now", "acknowledgeWithin": 0}]`),
			want:     strict.Error{Path: "$.clocks[0].acknowledgeWithin", Problem: cases.NoTime}},
		{name: "a clock given twice", document: small(spam("") + `, "clocks": [{"id": "a"}, {"id": "a"}]`),
			want: strict.Error{Path: "$.clocks[1].id", Problem: intake.RepeatedID}},
		{name: "a blank contact title", document: small(spam("") + `, "contact": {"title": {"en": "  "}}`),
			want: strict.Error{Path: "$.contact.title", Problem: intake.Blank}},
		{name: "a required reason it lacks",
			document: goldenDocument, options: intake.CatalogueOptions{Required: []string{"impersonation"}},
			want: strict.Error{Path: "$.reasons", Problem: intake.MissingReason}},
		{name: "65 reasons", document: small(reasons(65)),
			want: strict.Error{Path: "$.reasons", Problem: intake.TooMany}},
		{name: "17 clocks", document: small(spam("") + clocks(17)),
			want: strict.Error{Path: "$.clocks", Problem: intake.TooMany}},
		{name: "a title of 121 letters", document: small(titled(strings.Repeat("a", 121))),
			want: strict.Error{Path: "$.reasons[0].title", Problem: intake.TooLong}},
		{name: "a summary of 401 letters", document: small(spam(`, "summary": {"en": "` + strings.Repeat("a", 401) + `"}`)),
			want: strict.Error{Path: "$.reasons[0].summary", Problem: intake.TooLong}},
		{name: "a contact field of 255 letters",
			document: small(spam("") + `, "contact": {"title": {"en": "Help"}, "email": "` + strings.Repeat("a", 255) + `"}`),
			want:     strict.Error{Path: "$.contact.email", Problem: intake.TooLong}},
		{name: "a title over the app's own limit",
			document: small(spam("")), options: intake.CatalogueOptions{Limits: intake.CatalogueLimits{Title: 3}},
			want: strict.Error{Path: "$.reasons[0].title", Problem: intake.TooLong}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseCatalogue", []byte(test.document))
			_, err := intake.ParseCatalogue([]byte(test.document), test.options)
			var refusals strict.Errors
			if !errors.As(err, &refusals) || len(refusals) == 0 || refusals[0] != test.want {
				t.Errorf("error %v; want %v first", err, test.want)
			}
		})
	}
}

func TestParseCatalogueRefusesWhatStrictDoes(t *testing.T) {
	tests := []struct {
		name     string
		document string
		want     strict.Problem
	}{
		{"cut short", small(titled("Spam"))[:60], strict.Syntax},
		{"a trailing comma", small(titled("Spam") + `,`), strict.Syntax},
		{"two documents", small(titled("Spam")) + ` {}`, strict.TrailingData},
		{"a key given twice", `{"v": 1, ` + small(titled("Spam"))[1:], strict.DuplicateKey},
		{"a language given twice in words", small(strings.Replace(titled("A"), `"en": "A"`, `"en": "A", "en": "B"`, 1)),
			strict.DuplicateKey},
		{"nothing", ``, strict.Syntax},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseCatalogue", []byte(test.document))
			_, err := intake.ParseCatalogue([]byte(test.document), intake.CatalogueOptions{})
			var refusals strict.Errors
			if !errors.As(err, &refusals) || len(refusals) == 0 || refusals[0].Problem != test.want {
				t.Errorf("error %v; want %q", err, test.want)
			}
		})
	}
}

func TestParseCatalogueTakes(t *testing.T) {
	tests := []struct {
		name     string
		document string
	}{
		{"64 reasons", small(reasons(64))},
		{"16 clocks", small(spam("") + clocks(16))},
		{"a title of 120 joined emoji", small(titled(family(120)))},
		{"a summary of 400 joined emoji", small(spam(`, "summary": {"en": "` + family(400) + `"}`))},
		{"a contact field of 254 joined emoji",
			small(spam("") + `, "contact": {"title": {"en": "Help"}, "email": "` + family(254) + `"}`)},
		{"a Hindi title of 120 characters, more code points", small(titled(strings.Repeat("\u0928\u094d\u0926\u0940", 120)))},
		{"a reason for no kind", small(`"reasons": [{"id": "spam", "title": {"en": "Spam"}, "subjects": []}]`)},
		{"fields it doesn't know, at every level", `{"v": 1, "version": 3, "issuedDate": 1800000000,
 "languages": ["en"], "later": {"anything": [1, 2]},
 "reasons": [{"id": "spam", "title": {"en": "Spam", "fr": 7}, "subjects": ["item"], "colour": "red"}],
 "clocks": [{"id": "standard", "acknowledgeWithin": 60, "escalateWithin": 120}],
 "contact": {"title": {"en": "Help"}, "hours": "always"}}`},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzParseCatalogue", []byte(test.document))
			if _, err := intake.ParseCatalogue([]byte(test.document), intake.CatalogueOptions{}); err != nil {
				t.Error(err)
			}
		})
	}
}

// A document is refused alike on every reading, whatever order Go's maps hold its keys in: with more extras that
// aren't text than strict keeps refusals for, the first ones in the order of their keys, and then too many.
func TestACatalogueIsRefusedAlikeOnEveryReading(t *testing.T) {
	extras := make([]string, strict.MaximumRefusals+1)
	for index := range extras {
		extras[index] = `"k` + strconv.Itoa(100+index) + `": ` + strconv.Itoa(index)
	}
	document := small(spam(`, "extras": {` + strings.Join(extras, ", ") + `}`))
	testkit.CheckSeeds(t, "FuzzParseCatalogue", []byte(document))
	_, first := intake.ParseCatalogue([]byte(document), intake.CatalogueOptions{})
	refusals, isErrors := errors.AsType[strict.Errors](first)
	if !isErrors || len(refusals) != strict.MaximumRefusals+1 || refusals[0].Path != "$.reasons[0].extras.k100" ||
		refusals[strict.MaximumRefusals-1].Path != "$.reasons[0].extras.k115" {
		t.Fatalf("got %v; want the first %d extras, in the order of their keys, then too many", first,
			strict.MaximumRefusals)
	}
	for range 8 {
		if _, again := intake.ParseCatalogue([]byte(document), intake.CatalogueOptions{}); !reflect.DeepEqual(again,
			first) {
			t.Fatalf("read once: %v\nthen: %v", first, again)
		}
	}
}

func TestReasonsForAKind(t *testing.T) {
	catalogue, err := intake.ParseCatalogue([]byte(goldenDocument), intake.CatalogueOptions{})
	if err != nil {
		t.Fatal(err)
	}
	ids := func(reasons []intake.Reason) []string {
		var named []string
		for _, reason := range reasons {
			named = append(named, reason.ID)
		}
		return named
	}
	tests := []struct {
		kind   intake.SubjectKind
		first  []string
		groups map[string][]string
	}{
		{intake.Item, []string{"child-safety", "scam", "other"}, map[string][]string{"Rights": {"copyright"}}},
		{intake.Media, []string{"child-safety", "other"}, map[string][]string{"Rights": {"copyright"}}},
		{intake.Person, []string{"child-safety", "other"}, map[string][]string{}},
	}
	for _, test := range tests {
		first, groups := catalogue.ReasonsFor(test.kind)
		got := map[string][]string{}
		for _, group := range groups {
			got[group.Title] = ids(group.Reasons)
		}
		if !reflect.DeepEqual(ids(first), test.first) || !reflect.DeepEqual(got, test.groups) {
			t.Errorf("%s: first %v, groups %v; want %v, %v", test.kind, ids(first), got, test.first, test.groups)
		}
	}
}
