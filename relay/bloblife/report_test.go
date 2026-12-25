package bloblife_test

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
)

// reporter is the key that reports blobs in the tests.
var reporter = nostrtest.NewSigner("dave")

// other is a second photo the tests report, made up for them.
var other = contract.BlobRef{Hash: strings.Repeat("ef", 32), Type: "image/png", Size: 80_000}

// listing is the ID of an event that shows a reported photo, made up for the tests.
var listing = strings.Repeat("12", 32)

// details is what the tests' reports say in their content, which no draft or refusal may carry.
const details = "the seller's photo shows a stolen phone"

// reportingOptions are a namespace's for public images that takes reports, with clock classes for its labels.
func reportingOptions() bloblife.Options {
	options := publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyClean}))
	options.Policy.Reports, options.Policy.Classes = true, classes()
	return options
}

// signedReport is a report (NIP-56, kind 1984) signed by signer, with tags and the tests' details.
func signedReport(t *testing.T, signer nostrtest.Signer, tags ...[]string) nostr.Event {
	t.Helper()
	return signed(t, signer, nostr.Event{CreatedAt: start.Unix(), Kind: 1984, Tags: tags, Content: details})
}

// signed is event signed by signer.
func signed(t *testing.T, signer nostrtest.Signer, event nostr.Event) nostr.Event {
	t.Helper()
	event, err := signer.Sign(context.Background(), event)
	if err != nil {
		t.Fatalf("Sign: %v", err)
	}
	return event
}

// body is event's JSON, as a client sends it to PUT /report.
func body(t *testing.T, event nostr.Event) []byte {
	t.Helper()
	raw, err := event.MarshalJSON()
	if err != nil {
		t.Fatalf("MarshalJSON: %v", err)
	}
	return raw
}

// holding finds records by their blobs' hashes, as a server's index does.
func holding(records ...bloblife.Record) func(string) (bloblife.Record, bool) {
	return func(hash string) (bloblife.Record, bool) {
		for _, record := range records {
			if record.Blob.Hash == hash {
				return record, true
			}
		}
		return bloblife.Record{}, false
	}
}

// hashTags names count blobs made up for a test in x tags, each reported as spam.
func hashTags(count int) [][]string {
	tags := make([][]string, count)
	for index := range tags {
		tags[index] = []string{"x", fmt.Sprintf("%064x", index+1), "spam"}
	}
	return tags
}

// TestAMalformedReportIsRefused: a body that isn't a signed report naming blobs, as BUD-09 asks, or that names more
// than a report may, is refused with BadReport, and drafts nothing; its refusal never repeats what the report says.
func TestAMalformedReportIsRefused(t *testing.T) {
	life, _ := lifecycle(t, reportingOptions())
	held := holding(heldBy(t, alice, photo))
	valid := func(t *testing.T) nostr.Event {
		return signedReport(t, reporter, []string{"x", photo.Hash, "nudity"}, []string{"p", alice, "nudity"})
	}
	tests := []struct {
		name string
		body func(t *testing.T) []byte
	}{
		{"an empty body", func(*testing.T) []byte { return nil }},
		{"text that isn't JSON", func(*testing.T) []byte { return []byte(details) }},
		{"an array", func(*testing.T) []byte { return []byte("[]") }},
		{"a key an event doesn't have", func(t *testing.T) []byte {
			return append([]byte(`{"relay":"wss://relay.example",`), body(t, valid(t))[1:]...)
		}},
		{"a key given twice", func(t *testing.T) []byte {
			return append([]byte(`{"kind":1984,`), body(t, valid(t))[1:]...)
		}},
		{"a tag with no name", func(t *testing.T) []byte {
			return body(t, signedReport(t, reporter, []string{"x", photo.Hash, "nudity"}, []string{}))
		}},
		{"an event of another kind", func(t *testing.T) []byte {
			return body(t, signed(t, reporter, nostr.Event{CreatedAt: start.Unix(), Kind: 1,
				Tags: [][]string{{"x", photo.Hash, "nudity"}}, Content: details}))
		}},
		{"an ID that isn't its hash", func(t *testing.T) []byte {
			event := valid(t)
			event.Content = "changed after signing"
			return body(t, event)
		}},
		{"a signature by another key", func(t *testing.T) []byte {
			event := valid(t)
			event.PubKey = alice
			event.ID = event.ComputeID()
			return body(t, event)
		}},
		{"no x tag", func(t *testing.T) []byte {
			return body(t, signedReport(t, reporter, []string{"p", alice, "nudity"}))
		}},
		{"an x tag with no hash", func(t *testing.T) []byte {
			return body(t, signedReport(t, reporter, []string{"x", photo.Hash, "nudity"}, []string{"x"}))
		}},
		{"an x tag whose hash isn't lowercase hex", func(t *testing.T) []byte {
			return body(t, signedReport(t, reporter, []string{"x", strings.ToUpper(photo.Hash), "nudity"}))
		}},
		{"more x tags than a report may have", func(t *testing.T) []byte {
			tags := append(hashTags(bloblife.MaxReportedBlobs), []string{"x", photo.Hash, "nudity"})
			return body(t, signedReport(t, reporter, tags...))
		}},
		{"an e tag that isn't an event's ID", func(t *testing.T) []byte {
			return body(t, signedReport(t, reporter, []string{"x", photo.Hash, "nudity"}, []string{"e", "note1"}))
		}},
		{"a p tag that isn't a key", func(t *testing.T) []byte {
			return body(t, signedReport(t, reporter, []string{"x", photo.Hash, "nudity"}, []string{"p"}))
		}},
		{"more e and p tags than a report may have", func(t *testing.T) []byte {
			tags := [][]string{{"x", photo.Hash, "nudity"}, {"e", listing}}
			for index := range bloblife.MaxReportRefs {
				tags = append(tags, []string{"p", fmt.Sprintf("%064x", index+1)})
			}
			return body(t, signedReport(t, reporter, tags...))
		}},
		{"a body longer than a report may be", func(t *testing.T) []byte {
			return body(t, signed(t, reporter, nostr.Event{CreatedAt: start.Unix(), Kind: 1984,
				Tags: [][]string{{"x", photo.Hash, "nudity"}}, Content: strings.Repeat("a", bloblife.MaxReportBytes)}))
		}},
	}
	if drafts, err := life.Report(body(t, valid(t)), held); err != nil || len(drafts) != 1 {
		t.Fatalf("the valid report the cases change: %v, %v; want one draft", drafts, err)
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			drafts, err := life.Report(tc.body(t), held)
			if !errors.Is(err, bloblife.BadReport) || drafts != nil {
				t.Fatalf("Report: %v, %v; want %v and no draft", drafts, err, bloblife.BadReport)
			}
			if header := err.Error(); !strings.HasSuffix(header, " [blob.report]") || strings.Contains(header, "phone") {
				t.Fatalf("X-Reason %q; want words and [blob.report], never the report's", header)
			}
		})
	}
}

// TestAReportDraftsATicketAboutEachBlobItNames: each blob a report names that the server holds gets a ticket draft
// about it, from "blob.report", in the order the report names them and once each: its reason the type the report
// gives it, its class the one the policy gives that type or its default, the time, and its references the report,
// its author, the events and keys the report names, and the blob's owners, each once. No draft holds what the report
// says.
func TestAReportDraftsATicketAboutEachBlobItNames(t *testing.T) {
	life, clock := lifecycle(t, reportingOptions())
	photos := upload(t, life, bob, photo, upload(t, life, alice, photo, bloblife.Record{}))
	others := upload(t, life, carol, other, bloblife.Record{})
	report := signedReport(t, reporter,
		[]string{"x", photo.Hash, "nudity"},
		[]string{"e", listing, "nudity"},
		[]string{"p", alice, "nudity"},
		[]string{"server", "https://blobs.example"},
		[]string{"x", other.Hash, "spam"},
		[]string{"x", photo.Hash, "spam"},
	)
	clock.Advance(time.Minute)

	drafts, err := life.Report(body(t, report), holding(photos, others))
	if err != nil {
		t.Fatalf("Report: %v", err)
	}
	about := func(blob contract.BlobRef, reason, class string, keys ...string) contract.TicketDraft {
		refs := []contract.Ref{{Type: contract.RefEvent, Value: report.ID}, {Type: contract.RefKey,
			Value: reporter.PublicKey()}, {Type: contract.RefEvent, Value: listing}}
		return contract.TicketDraft{Subject: contract.Ref{Type: contract.RefBlob, Value: blob.Hash}, ReasonID: reason,
			Class: class, Source: "blob.report", At: start.Add(time.Minute), Refs: append(refs, keyRefs(keys...)...)}
	}
	want := []contract.TicketDraft{
		about(photo, "nudity", "intimate-images", alice, bob),
		about(other, "spam", "review", alice, carol),
	}
	if !reflect.DeepEqual(drafts, want) {
		t.Fatalf("drafts\n%+v\nwant\n%+v", drafts, want)
	}
	for _, draft := range drafts {
		written, err := draft.MarshalJSON()
		if err != nil {
			t.Fatalf("a draft doesn't validate: %v", err)
		}
		if bytes.Contains(written, []byte("phone")) {
			t.Fatalf("a draft carries the report's words: %s", written)
		}
	}
}

// TestAReportsTypeIsOneOfNIP56s: a blob's reason is the type the report's x tag gives it when that is one of NIP-56's
// types, and "other" for any other type, or none.
func TestAReportsTypeIsOneOfNIP56s(t *testing.T) {
	life, _ := lifecycle(t, reportingOptions())
	held := holding(heldBy(t, alice, photo))
	tests := []struct {
		tag    []string
		reason string
	}{
		{[]string{"x", photo.Hash, "nudity"}, "nudity"},
		{[]string{"x", photo.Hash, "malware"}, "malware"},
		{[]string{"x", photo.Hash, "profanity"}, "profanity"},
		{[]string{"x", photo.Hash, "illegal"}, "illegal"},
		{[]string{"x", photo.Hash, "spam"}, "spam"},
		{[]string{"x", photo.Hash, "impersonation"}, "impersonation"},
		{[]string{"x", photo.Hash, "other"}, "other"},
		{[]string{"x", photo.Hash, "abuse.match"}, "other"},
		{[]string{"x", photo.Hash, "Nudity"}, "other"},
		{[]string{"x", photo.Hash, ""}, "other"},
		{[]string{"x", photo.Hash}, "other"},
	}
	for _, tc := range tests {
		t.Run(strings.Join(tc.tag[2:], ","), func(t *testing.T) {
			drafts, err := life.Report(body(t, signedReport(t, reporter, tc.tag)), held)
			if err != nil || len(drafts) != 1 || drafts[0].ReasonID != tc.reason {
				t.Fatalf("Report: %+v, %v; want one draft for %q", drafts, err, tc.reason)
			}
		})
	}
}

// TestAReportOfNoBlobTheServerHoldsIsRefused: a report that names only blobs the server doesn't hold is refused with
// NotHeld; one that names some it holds drafts for those.
func TestAReportOfNoBlobTheServerHoldsIsRefused(t *testing.T) {
	life, _ := lifecycle(t, reportingOptions())
	held := holding(heldBy(t, alice, photo))
	drafts, err := life.Report(body(t, signedReport(t, reporter, []string{"x", other.Hash, "spam"})), held)
	if !errors.Is(err, bloblife.NotHeld) || drafts != nil {
		t.Fatalf("a report of a blob the server doesn't hold: %v, %v; want %v", drafts, err, bloblife.NotHeld)
	}
	if header := err.Error(); !strings.HasSuffix(header, " [blob.unknown]") || strings.Contains(header, other.Hash) {
		t.Fatalf("X-Reason %q; want words and [blob.unknown], never the hash", header)
	}
	drafts, err = life.Report(body(t, signedReport(t, reporter, []string{"x", other.Hash, "spam"},
		[]string{"x", photo.Hash, "spam"})), held)
	if err != nil || len(drafts) != 1 || drafts[0].Subject.Value != photo.Hash {
		t.Fatalf("a report of a blob held and one not: %+v, %v; want one draft, about the one held", drafts, err)
	}
}

// TestANamespaceThatTakesNoReportsRefusesThem: a namespace's policy takes no report unless it says so, and refuses
// every report with NoReports; one that takes them gives the class of a ticket no label names.
func TestANamespaceThatTakesNoReportsRefusesThem(t *testing.T) {
	options := reportingOptions()
	options.Policy.Reports = false
	life, _ := lifecycle(t, options)
	report := body(t, signedReport(t, reporter, []string{"x", photo.Hash, "nudity"}))
	if drafts, err := life.Report(report, holding(heldBy(t, alice, photo))); !errors.Is(err, bloblife.NoReports) ||
		drafts != nil {
		t.Fatalf("a report where none are taken: %v, %v; want %v", drafts, err, bloblife.NoReports)
	}

	options = sealedOptions()
	options.Policy.Reports = true
	options.Bans, options.Now = noBans, func() time.Time { return start }
	if life, err := bloblife.New(options); !errors.Is(err, bloblife.ErrOptions) || life != nil {
		t.Fatalf("New, taking reports with no default class: %v; want %v", err, bloblife.ErrOptions)
	}
	options.Policy.DefaultClass = "review"
	if _, err := bloblife.New(options); err != nil {
		t.Fatalf("New, taking reports with a default class: %v", err)
	}
}

// TestAReportTheServerGotWrongIsRefused: values the server should never give, a lookup that isn't one or that finds
// another blob's record, are refused with ErrInput.
func TestAReportTheServerGotWrongIsRefused(t *testing.T) {
	life, _ := lifecycle(t, reportingOptions())
	report := body(t, signedReport(t, reporter, []string{"x", photo.Hash, "nudity"}))
	wrong := func(string) (bloblife.Record, bool) { return heldBy(t, alice, other), true }
	for name, held := range map[string]func(string) (bloblife.Record, bool){"no lookup": nil, "another's": wrong} {
		if drafts, err := life.Report(report, held); !errors.Is(err, bloblife.ErrInput) || drafts != nil {
			t.Fatalf("%s: %v, %v; want %v", name, drafts, err, bloblife.ErrInput)
		}
	}
}

// TestAReportsDraftFitsOneDraft: a report naming as many events and keys as a report may, of a blob with as many
// owners as a policy may keep, with the longest class, drafts tickets that each fit one draft.
func TestAReportsDraftFitsOneDraft(t *testing.T) {
	options := reportingOptions()
	options.Policy.MaxOwners = bloblife.MostOwners
	options.Policy.DefaultClass = strings.Repeat("b", 64)
	life, _ := lifecycle(t, options)
	record := bloblife.Record{}
	for index := range bloblife.MostOwners {
		record = upload(t, life, fmt.Sprintf("%064x", index+1), photo, record)
	}
	tags := append(hashTags(bloblife.MaxReportedBlobs-1), []string{"x", photo.Hash, "impersonation"})
	for index := range bloblife.MaxReportRefs {
		tags = append(tags, []string{"e", fmt.Sprintf("%064x", index+1000)})
	}
	drafts, err := life.Report(body(t, signedReport(t, reporter, tags...)), holding(record))
	if err != nil || len(drafts) != 1 {
		t.Fatalf("Report: %v, %v; want one draft", drafts, err)
	}
	if got, want := len(drafts[0].Refs), 2+bloblife.MaxReportRefs+bloblife.MostOwners; got != want {
		t.Fatalf("%d references; want %d", got, want)
	}
	if err := drafts[0].Validate(); err != nil {
		t.Fatalf("the longest draft doesn't validate: %v", err)
	}
}

// TestAReportByABannedKeyIsRefused: a key the ban list bans is refused everywhere, so a report its signature proves
// it sent is refused with BannedKey and drafts nothing. A report that only claims a banned key, with another key's
// signature, is refused with BadReport, so the answer tells no one whom the list bans; a report by a key whose ban
// was lifted, or one naming a banned key, drafts as any other.
func TestAReportByABannedKeyIsRefused(t *testing.T) {
	ban := bans.Entry{Subject: bans.Key, Value: reporter.PublicKey(), Why: "spam.reports", Ticket: "T-5",
		At: start.Add(-time.Hour)}
	lifted := ban
	lifted.Lift, lifted.Why, lifted.At = true, "appeal.upheld", start.Add(-time.Minute)
	named := ban
	named.Value = alice
	report := func(t *testing.T) nostr.Event {
		return signedReport(t, reporter, []string{"x", photo.Hash, "spam"}, []string{"p", alice, "spam"})
	}
	claimed := func(t *testing.T) []byte {
		event := signedReport(t, nostrtest.NewSigner("erin"), []string{"x", photo.Hash, "spam"})
		event.PubKey = reporter.PublicKey()
		event.ID = event.ComputeID()
		return body(t, event)
	}
	tests := []struct {
		name    string
		entries []bans.Entry
		body    func(*testing.T) []byte
		want    error
	}{
		{"a report by a banned key", []bans.Entry{ban}, func(t *testing.T) []byte { return body(t, report(t)) },
			bloblife.BannedKey},
		{"a report claiming a banned key, signed by another", []bans.Entry{ban}, claimed, bloblife.BadReport},
		{"a report by a key whose ban was lifted", []bans.Entry{ban, lifted},
			func(t *testing.T) []byte { return body(t, report(t)) }, nil},
		{"a report naming a banned key", []bans.Entry{named}, func(t *testing.T) []byte { return body(t, report(t)) },
			nil},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			options := reportingOptions()
			options.Bans = banList(t, tc.entries...)
			life, _ := lifecycle(t, options)
			drafts, err := life.Report(tc.body(t), holding(heldBy(t, alice, photo)))
			if tc.want == nil {
				if err != nil || len(drafts) != 1 {
					t.Fatalf("Report: %v, %v; want one draft", drafts, err)
				}
				return
			}
			if !errors.Is(err, tc.want) || drafts != nil {
				t.Fatalf("Report: %v, %v; want %v and no draft", drafts, err, tc.want)
			}
			if header := err.Error(); strings.Contains(header, reporter.PublicKey()) {
				t.Fatalf("X-Reason %q names the key", header)
			}
		})
	}
}
