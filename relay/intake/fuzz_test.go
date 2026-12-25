package intake_test

import (
	"cmp"
	"encoding/json"
	"errors"
	"net/url"
	"reflect"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// FuzzParseCatalogue reads any document as a catalogue, with no options and with an app's own: two languages, a
// required reason and small limits. It holds ParseCatalogue to what it promises: a refusal within strict's bounds
// (testkit.CheckRefusal), and the zero Catalogue with it; the same result on every reading; and a catalogue it takes
// that keeps its rules (checkCatalogue). Its seeds hold the golden document and every document a unit table reads.
func FuzzParseCatalogue(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(), []byte(goldenDocument))
	options := []intake.CatalogueOptions{{}, {Languages: []string{"hi", "en"}, Required: []string{"scam"},
		Limits: intake.CatalogueLimits{Reasons: 2, Clocks: 1, Title: 8, Summary: 16, Contact: 8}}}
	tag := regexp.MustCompile(`^[A-Za-z0-9]{1,8}(-[A-Za-z0-9]{1,8})*$`)
	f.Fuzz(func(t *testing.T, document []byte) {
		for _, option := range options {
			catalogue, err := intake.ParseCatalogue(document, option)
			testkit.CheckRefusal(t, err)
			again, errAgain := intake.ParseCatalogue(document, option)
			if !reflect.DeepEqual(again, catalogue) || !reflect.DeepEqual(errAgain, err) {
				t.Fatalf("read once as %+v, %v; then as %+v, %v", catalogue, err, again, errAgain)
			}
			if err != nil {
				if !reflect.DeepEqual(catalogue, intake.Catalogue{}) {
					t.Errorf("refused a catalogue, giving %+v", catalogue)
				}
				continue
			}
			if !tag.MatchString(catalogue.Language) {
				t.Errorf("took a catalogue in the language %q", catalogue.Language)
			}
			checkCatalogue(t, catalogue, option)
		}
	})
}

// checkCatalogue checks a catalogue ParseCatalogue took against its doc: a version and a date JSON carries exactly,
// the date in UTC; no more reasons and clocks than the limits allow, none with another's ID, and every reason the
// options require; each ID 1 to 128 bytes of UTF-8; a clock's times from zero, in whole seconds; a reason's clock one
// the catalogue gives, its subjects and asks once each in their order, no pinned reason in a group, nor an anonymous
// one that asks for a contact; words that aren't blank; and links that are absolute.
func checkCatalogue(t *testing.T, catalogue intake.Catalogue, options intake.CatalogueOptions) {
	t.Helper()
	const largestWhole = 1<<53 - 1
	if catalogue.Version < -largestWhole || catalogue.Version > largestWhole ||
		catalogue.Issued.Unix() < -largestWhole || catalogue.Issued.Unix() > largestWhole ||
		catalogue.Issued.Location() != time.UTC {
		t.Errorf("took version %d, issued %v", catalogue.Version, catalogue.Issued)
	}
	mostReasons, mostClocks := cmp.Or(options.Limits.Reasons, intake.DefaultMostReasons),
		cmp.Or(options.Limits.Clocks, intake.DefaultMostClocks)
	if len(catalogue.Reasons) > mostReasons || len(catalogue.Clocks) > mostClocks {
		t.Errorf("took %d reasons and %d clocks, over %d and %d", len(catalogue.Reasons), len(catalogue.Clocks),
			mostReasons, mostClocks)
	}
	clocks := map[string]bool{}
	for _, clock := range catalogue.Clocks {
		checkID(t, clock.ID, clocks)
		for _, within := range []time.Duration{clock.AcknowledgeWithin, clock.ResolveWithin} {
			if within < 0 || within%time.Second != 0 {
				t.Errorf("took the clock %+v", clock)
			}
		}
	}
	reasons := map[string]bool{}
	for _, reason := range catalogue.Reasons {
		checkID(t, reason.ID, reasons)
		checkReason(t, reason, clocks)
	}
	for _, id := range options.Required {
		if !reasons[id] {
			t.Errorf("took a catalogue without the reason %q it must give", id)
		}
	}
	if contact := catalogue.Contact; contact != nil {
		checkWords(t, contact.Title, true)
		for _, field := range []string{contact.Name, contact.Email, contact.Phone, contact.Address} {
			checkWords(t, field, false)
		}
		checkLink(t, contact.URL)
	}
	checkLink(t, catalogue.AppealRoute)
}

// checkReason checks a reason a catalogue took: its clock one of clocks, its subjects and asks once each in their
// order, not pinned in a group, nor anonymous and asking for a contact, and its words not blank.
func checkReason(t *testing.T, reason intake.Reason, clocks map[string]bool) {
	t.Helper()
	if reason.ClockID != "" && !clocks[reason.ClockID] {
		t.Errorf("took the reason %q on the clock %q, which the catalogue doesn't give", reason.ID, reason.ClockID)
	}
	if !isInOrder(reason.Subjects, []intake.SubjectKind{intake.Person, intake.Item, intake.Message, intake.Media}) ||
		!isInOrder(reason.Asks, []intake.Ask{intake.AskOnBehalf, intake.AskContact, intake.AskLinks, intake.AskEvidence}) {
		t.Errorf("took the reason %q for %q, asking %q", reason.ID, reason.Subjects, reason.Asks)
	}
	if reason.Pinned && reason.Group != "" || reason.Anonymous && slices.Contains(reason.Asks, intake.AskContact) {
		t.Errorf("took the reason %+v", reason)
	}
	checkWords(t, reason.Title, true)
	checkWords(t, reason.Summary, false)
	checkWords(t, reason.Group, false)
}

// checkID checks that id is 1 to 128 bytes of UTF-8, and that no ID in seen is it; it adds it to seen.
func checkID(t *testing.T, id string, seen map[string]bool) {
	t.Helper()
	if len(id) == 0 || len(id) > 128 || !utf8.ValidString(id) || seen[id] {
		t.Errorf("took the ID %q", id)
	}
	seen[id] = true
}

// checkWords checks that words aren't blank, nothing but Unicode's white space: unless they may be left out, and are.
func checkWords(t *testing.T, words string, isRequired bool) {
	t.Helper()
	if (isRequired || words != "") && strings.TrimFunc(words, unicode.IsSpace) == "" {
		t.Errorf("took the words %q", words)
	}
}

// checkLink checks that link is absolute, unless it's empty.
func checkLink(t *testing.T, link string) {
	t.Helper()
	if parsed, err := url.Parse(link); link != "" && (err != nil || !parsed.IsAbs()) {
		t.Errorf("took the link %q", link)
	}
}

// isInOrder reports whether values are each in order once, in order's order.
func isInOrder[Value comparable](values, order []Value) bool {
	at := -1
	for _, value := range values {
		index := slices.Index(order, value)
		if index <= at {
			return false
		}
		at = index
	}
	return true
}

// FuzzParseReporter reads any document as a reporter's material and holds ParseReporter to what it promises: a
// refusal within strict's bounds, and the zero Reporter with it; and a reporter it takes, with a key of 64 lowercase
// hex digits or none, a key or a contact, and JSON, as encoding/json writes it, that reads back as the same reporter.
// Its seeds hold every reporter a unit table reads.
func FuzzParseReporter(f *testing.F) {
	testkit.CheckSeeds(f, f.Name(), []byte(`{"key":"`+seller+`","contact":"a contact"}`))
	hex64 := regexp.MustCompile(`^[0-9a-f]{64}$`)
	f.Fuzz(func(t *testing.T, raw []byte) {
		reporter, err := intake.ParseReporter(raw)
		testkit.CheckRefusal(t, err)
		if err != nil {
			if reporter != (intake.Reporter{}) {
				t.Errorf("refused a reporter, giving %+v", reporter)
			}
			return
		}
		if reporter.Key != "" && !hex64.MatchString(reporter.Key) || reporter == (intake.Reporter{}) {
			t.Errorf("took the reporter %+v", reporter)
		}
		written, err := json.Marshal(reporter)
		if err != nil {
			t.Fatal(err)
		}
		if again, err := intake.ParseReporter(written); err != nil || again != reporter {
			t.Errorf("took %+v; written as %s, it reads back as %+v, %v", reporter, written, again, err)
		}
	})
}

// reportEvent is the fuzzed form of a report's event: its fields as encoding/json reads them, with no ID or
// signature, which ParseReport doesn't check.
type reportEvent struct {
	PubKey    string     `json:"pubkey"`
	CreatedAt int64      `json:"created_at"`
	Kind      nostr.Kind `json:"kind"`
	Tags      [][]string `json:"tags"`
	Content   string     `json:"content"`
}

// seedReport checks that FuzzParseReport's seeds hold event, as its fuzzed form.
func seedReport(t testing.TB, event nostr.Event) {
	t.Helper()
	data, err := json.Marshal(reportEvent{PubKey: event.PubKey, CreatedAt: event.CreatedAt, Kind: event.Kind,
		Tags: event.Tags, Content: event.Content})
	if err != nil {
		t.Fatal(err)
	}
	testkit.CheckSeeds(t, "FuzzParseReport", data)
}

// FuzzParseReport reads any event, from its fuzzed form, as a report, and holds ParseReport to what it promises: one
// of its four errors, and the zero Report with it; and a report it takes, of a report's kind, made when the event
// says, in UTC, by its author, with its content, whose person is a key, whose ID and reason are identifiers if given,
// whose category is NIP-56's or other, whose links and evidence links are absolute, and whose Tags are the event's
// own, in their order. Its seeds hold every report a unit table reads.
func FuzzParseReport(f *testing.F) {
	seedReport(f, nostr.Event{Kind: intake.KindReport, PubKey: seller, CreatedAt: 1_800_000_000,
		Tags: [][]string{{"p", seller, "spam"}}, Content: "Posted the same thing many times"})
	hex64 := regexp.MustCompile(`^[0-9a-f]{64}$`)
	categories := []string{"nudity", "malware", "profanity", "illegal", "spam", "impersonation", "other", ""}
	f.Fuzz(func(t *testing.T, raw []byte) {
		var event reportEvent
		if json.Unmarshal(raw, &event) != nil {
			return
		}
		report, err := intake.ParseReport(nostr.Event{PubKey: event.PubKey, CreatedAt: event.CreatedAt,
			Kind: event.Kind, Tags: event.Tags, Content: event.Content})
		if err != nil {
			if !slices.ContainsFunc([]error{intake.NotAReport, intake.BadKey, intake.BadEventID, intake.Malformed},
				func(known error) bool { return errors.Is(err, known) }) {
				t.Errorf("refused a report with %v", err)
			}
			if !reflect.DeepEqual(report, intake.Report{}) {
				t.Errorf("refused a report, giving %+v", report)
			}
			return
		}
		if event.Kind != intake.KindReport || !report.Created.Equal(time.Unix(event.CreatedAt, 0)) ||
			report.Created.Location() != time.UTC || report.From != event.PubKey || report.Details != event.Content {
			t.Errorf("read %+v from %+v", report, event)
		}
		if !hex64.MatchString(report.Subject.Person) || !slices.Contains(categories, report.Category) {
			t.Errorf("took a report about %q, as %q", report.Subject.Person, report.Category)
		}
		for _, id := range []string{report.ID, report.Reason} {
			if id != "" && (len(id) > 128 || !utf8.ValidString(id)) {
				t.Errorf("took a report with the ID or reason %q", id)
			}
		}
		links := slices.Clone(report.Links)
		for _, evidence := range report.Evidence {
			if evidence.Kind == intake.EvidenceLink {
				links = append(links, evidence.URL)
			}
		}
		for _, link := range links {
			if parsed, err := url.Parse(link); err != nil || parsed.Scheme == "" {
				t.Errorf("took the link %q", link)
			}
		}
		if !isSubsequence(report.Tags, event.Tags) {
			t.Errorf("took tags %q, which aren't the event's %q in order", report.Tags, event.Tags)
		}
	})
}

// isSubsequence reports whether each of some is one of all, in all's order.
func isSubsequence(some, all [][]string) bool {
	for _, tag := range all {
		if len(some) > 0 && slices.Equal(some[0], tag) {
			some = some[1:]
		}
	}
	return len(some) == 0
}
