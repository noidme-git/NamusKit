package intake_test

import (
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

func TestParseReport(t *testing.T) {
	const (
		message = "3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c"
		other   = "6d216a825bb0f724396e50fb84ecc3918aa4a739ebd0f9d47b742689b027f88e"
	)
	bicycle := "30402:" + seller + ":bicycle"
	created := time.Unix(1_800_000_000, 0).UTC()
	report := func(tags ...[]string) nostr.Event {
		return nostr.Event{PubKey: reporter.PublicKey(), CreatedAt: 1_800_000_000, Kind: intake.KindReport, Tags: tags,
			Content: "Posted the same thing many times"}
	}
	read := func(subject intake.Subject, category string) intake.Report {
		return intake.Report{Category: category, Subject: subject, Details: "Posted the same thing many times",
			Created: created, From: reporter.PublicKey()}
	}
	with := func(r intake.Report, change func(*intake.Report)) intake.Report {
		change(&r)
		return r
	}
	item := intake.Subject{Kind: intake.Item, Person: seller, Address: bicycle}
	tests := []struct {
		name  string
		event nostr.Event
		want  intake.Report
	}{
		{"a person", report([]string{"p", seller, "impersonation"}, []string{"reason", "harm"},
			[]string{"report", "report-a-person"}),
			with(read(intake.Subject{Kind: intake.Person, Person: seller}, "impersonation"), func(r *intake.Report) {
				r.ID, r.Reason = "report-a-person", "harm"
			})},
		{"an item", report([]string{"a", bicycle, "spam"}, []string{"p", seller}, []string{"reason", "scam"},
			[]string{"report", "report-an-item"}),
			with(read(item, "spam"), func(r *intake.Report) { r.ID, r.Reason = "report-an-item", "scam" })},
		{"a message", report([]string{"e", message, "profanity"}, []string{"p", seller}),
			read(intake.Subject{Kind: intake.Message, Person: seller, Event: message}, "profanity")},
		{"a photo in a message, on a server", report([]string{"x", photo, "nudity"}, []string{"e", message, "nudity"},
			[]string{"server", "https://blobs.example.com"}, []string{"p", seller}),
			read(intake.Subject{Kind: intake.Media, Person: seller, Event: message, SHA256: photo,
				Server: "https://blobs.example.com"}, "nudity")},
		{"a photo on its own", report([]string{"x", photo, "malware"}, []string{"p", seller}),
			read(intake.Subject{Kind: intake.Media, Person: seller, SHA256: photo}, "malware")},
		{"a photo whose server tag holds no link, which stays a tag", report([]string{"x", photo, "malware"},
			[]string{"server", "not a link"}, []string{"p", seller}),
			with(read(intake.Subject{Kind: intake.Media, Person: seller, SHA256: photo}, "malware"),
				func(r *intake.Report) { r.Tags = [][]string{{"server", "not a link"}} })},
		{"a photo's first server tag that holds a link", report([]string{"x", photo, "malware"},
			[]string{"server", "blobs.example.com"}, []string{"server", "https://blobs.example.com"},
			[]string{"p", seller}),
			with(read(intake.Subject{Kind: intake.Media, Person: seller, SHA256: photo,
				Server: "https://blobs.example.com"}, "malware"),
				func(r *intake.Report) { r.Tags = [][]string{{"server", "blobs.example.com"}} })},
		{"everything a report may carry", report([]string{"a", bicycle, "spam"}, []string{"p", seller},
			[]string{"reason", "scam"}, []string{"report", "report-everything"}, []string{"on-behalf", "true"},
			[]string{"contact", "the front desk"}, []string{"link", "https://example.com/first"},
			[]string{"evidence", "message", "message-7", "AAEC+vv8"}, []string{"evidence", "media", photo},
			[]string{"evidence", "link", "https://example.net/post/9"}),
			with(read(item, "spam"), func(r *intake.Report) {
				r.ID, r.Reason, r.OnBehalf, r.Contact = "report-everything", "scam", true, "the front desk"
				r.Links = []string{"https://example.com/first"}
				r.Evidence = []intake.Evidence{
					{Kind: intake.EvidenceMessage, ID: "message-7", Proof: []byte{0, 1, 2, 0xfa, 0xfb, 0xfc}},
					{Kind: intake.EvidenceMedia, ID: photo},
					{Kind: intake.EvidenceLink, URL: "https://example.net/post/9"},
				}
			})},
		{"the tags it doesn't read, in order", report([]string{"e", message, "spam"}, []string{"p", seller},
			[]string{"L", "example.reasons"}, []string{"p", other}, []string{"l", "repeated-posts", "example.reasons"}),
			with(read(intake.Subject{Kind: intake.Message, Person: seller, Event: message}, "spam"),
				func(r *intake.Report) {
					r.Tags = [][]string{{"L", "example.reasons"}, {"p", other}, {"l", "repeated-posts", "example.reasons"}}
				})},
		{"an address before an event, which stays a tag", report([]string{"e", message, "spam"},
			[]string{"a", bicycle, "illegal"}, []string{"p", seller}),
			with(read(item, "illegal"), func(r *intake.Report) { r.Tags = [][]string{{"e", message, "spam"}} })},
		{"the category in the p tag when the subject's tag has none", report([]string{"e", message},
			[]string{"p", seller, "spam"}),
			read(intake.Subject{Kind: intake.Message, Person: seller, Event: message}, "spam")},
		{"a category NIP-56 doesn't name reads as other", report([]string{"p", seller, "fraud"}),
			read(intake.Subject{Kind: intake.Person, Person: seller}, "other")},
		{"no category reads as other", report([]string{"p", seller}),
			read(intake.Subject{Kind: intake.Person, Person: seller}, "other")},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			seedReport(t, test.event)
			got, err := intake.ParseReport(test.event)
			if err != nil {
				t.Fatal(err)
			}
			if !reflect.DeepEqual(got, test.want) {
				t.Errorf("got  %+v\nwant %+v", got, test.want)
			}
		})
	}
}

func TestParseReportRefuses(t *testing.T) {
	bicycle := "30402:" + seller + ":bicycle"
	report := func(tags ...[]string) nostr.Event {
		return nostr.Event{PubKey: reporter.PublicKey(), CreatedAt: 1_800_000_000, Kind: intake.KindReport, Tags: tags}
	}
	item := func(tags ...[]string) nostr.Event {
		return report(append([][]string{{"a", bicycle, "spam"}, {"p", seller}}, tags...)...)
	}
	note := report([]string{"p", seller})
	note.Kind = 1
	tests := []struct {
		name  string
		event nostr.Event
		want  error
	}{
		{"another kind", note, intake.NotAReport},
		{"no p tag", report([]string{"e", photo, "spam"}), intake.Malformed},
		{"a p tag with no value", report([]string{"p"}), intake.Malformed},
		{"a p tag that isn't a key", report([]string{"p", "not-a-key", "spam"}), intake.BadKey},
		{"a key in capitals", report([]string{"p", strings.ToUpper(seller)}), intake.BadKey},
		{"an address of someone else", report([]string{"a", "30402:" + photo + ":bicycle"}, []string{"p", seller}),
			intake.Malformed},
		{"an address no event has", report([]string{"a", "1:" + seller + ":bicycle"}, []string{"p", seller}),
			intake.Malformed},
		{"a photo's hash in capitals", report([]string{"x", strings.ToUpper(photo)}, []string{"p", seller}),
			intake.Malformed},
		{"an e tag that isn't an ID", report([]string{"e", "not-an-id", "spam"}, []string{"p", seller}),
			intake.BadEventID},
		{"a photo's message that isn't an ID", report([]string{"x", photo}, []string{"e", "not-an-id"},
			[]string{"p", seller}), intake.BadEventID},
		{"two reasons", item([]string{"reason", "scam"}, []string{"reason", "harm"}), intake.Malformed},
		{"two IDs", item([]string{"report", "a"}, []string{"report", "b"}), intake.Malformed},
		{"an empty reason", item([]string{"reason", ""}), intake.Malformed},
		{"an ID longer than 128 bytes", item([]string{"report", strings.Repeat("a", 129)}), intake.Malformed},
		{"on behalf, said as false", item([]string{"on-behalf", "false"}), intake.Malformed},
		{"an empty contact", item([]string{"contact", ""}), intake.Malformed},
		{"two contacts", item([]string{"contact", "a"}, []string{"contact", "b"}), intake.Malformed},
		{"a relative link", item([]string{"link", "post/9"}), intake.Malformed},
		{"evidence of a kind it doesn't know", item([]string{"evidence", "voice", "v-1"}), intake.Malformed},
		{"a proof that isn't base64", item([]string{"evidence", "message", "m-1", "not base64"}), intake.Malformed},
		{"a message with no proof", item([]string{"evidence", "message", "m-1"}), intake.Malformed},
		{"media with no ID", item([]string{"evidence", "media"}), intake.Malformed},
		{"a link that's relative", item([]string{"evidence", "link", "post/9"}), intake.Malformed},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			seedReport(t, test.event)
			if _, err := intake.ParseReport(test.event); err != test.want {
				t.Errorf("error %v; want %v", err, test.want)
			}
		})
	}
}

func TestSubjectAsACaseNamesIt(t *testing.T) {
	const message = "3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c"
	bicycle := "30402:" + seller + ":bicycle"
	tests := []struct {
		subject intake.Subject
		want    cases.Subject
	}{
		{intake.Subject{Kind: intake.Person, Person: seller}, cases.Subject{Type: cases.SubjectKey, Value: seller}},
		{intake.Subject{Kind: intake.Item, Person: seller, Address: bicycle},
			cases.Subject{Type: cases.SubjectAddress, Value: bicycle}},
		{intake.Subject{Kind: intake.Message, Person: seller, Event: message},
			cases.Subject{Type: cases.SubjectEvent, Value: message}},
		{intake.Subject{Kind: intake.Media, Person: seller, Event: message, SHA256: photo},
			cases.Subject{Type: cases.SubjectBlob, Value: photo}},
	}
	for _, test := range tests {
		if got := test.subject.Case(); got != test.want {
			t.Errorf("%s: %+v; want %+v", test.subject.Kind, got, test.want)
		}
	}
}
