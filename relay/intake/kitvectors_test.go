package intake_test

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"math"
	"reflect"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// catalogueInput is a catalogue's document as its operator signs it, with the languages a device prefers, the one
// preferred first, and the IDs of the reasons it requires.
type catalogueInput struct {
	Document  string   `json:"document"`
	Languages []string `json:"languages"`
	Required  []string `json:"required"`
}

// catalogueExpect is what the kit makes of a document: the language it picked and what it offers a person reporting
// each kind of subject; or, for a document it refuses, the error invalidCatalogue.
type catalogueExpect struct {
	Language string                    `json:"language"`
	Kinds    map[string]catalogueOffer `json:"kinds"`
	Error    string                    `json:"error"`
}

// catalogueOffer is what a person reporting one kind of subject is offered: the first reasons, then the groups.
type catalogueOffer struct {
	First  []catalogueReason `json:"first"`
	Groups []catalogueGroup  `json:"groups"`
}

// catalogueGroup is a group of reasons under its title.
type catalogueGroup struct {
	Reasons []catalogueReason `json:"reasons"`
	Title   string            `json:"title"`
}

// catalogueReason is a reason as a person is offered it, in the language picked: its summary empty when it has none.
type catalogueReason struct {
	ID      string `json:"id"`
	Summary string `json:"summary"`
	Title   string `json:"title"`
}

// subjectKinds are the four kinds of subject a catalogue offers reasons for, by the names the kit gives them.
var subjectKinds = []intake.SubjectKind{intake.Person, intake.Item, intake.Message, intake.Media}

// offerOf is what ReasonsFor offers, as the kit writes an offer.
func offerOf(first []intake.Reason, groups []intake.Group) catalogueOffer {
	reasonsOf := func(reasons []intake.Reason) []catalogueReason {
		offered := []catalogueReason{}
		for _, reason := range reasons {
			offered = append(offered, catalogueReason{ID: reason.ID, Summary: reason.Summary, Title: reason.Title})
		}
		return offered
	}
	offer := catalogueOffer{First: reasonsOf(first), Groups: []catalogueGroup{}}
	for _, group := range groups {
		offer.Groups = append(offer.Groups, catalogueGroup{Reasons: reasonsOf(group.Reasons), Title: group.Title})
	}
	return offer
}

// ParseCatalogue takes the catalogues the kit takes and refuses those it refuses, so an intake checks reports
// against the catalogue people's devices show: it picks the kit's language from a device's preferences, and offers
// the kit's reasons, in the kit's order and words, for each kind of subject. The kit has written the area, so a run
// without it fails.
func TestCatalogueVectors(t *testing.T) {
	vectors.Require(t, "catalogue").Run(t, func(t *testing.T, c vectors.Case) {
		var input catalogueInput
		var expect catalogueExpect
		c.Decode(t, &input, &expect)
		got, err := intake.ParseCatalogue([]byte(input.Document),
			intake.CatalogueOptions{Languages: input.Languages, Required: input.Required})
		switch {
		case expect.Error != "":
			var refusals strict.Errors
			if expect.Error != "invalidCatalogue" {
				t.Fatalf("the kit refuses the document as %q, which this test doesn't know", expect.Error)
			}
			if !errors.As(err, &refusals) || len(refusals) == 0 {
				t.Fatalf("ParseCatalogue = %v; the kit refuses the document, so want its refusals", err)
			}
		case err != nil:
			t.Fatalf("ParseCatalogue: %v; the kit takes the document", err)
		default:
			offers := map[string]catalogueOffer{}
			for _, kind := range subjectKinds {
				offers[string(kind)] = offerOf(got.ReasonsFor(kind))
			}
			if got.Language != expect.Language {
				t.Errorf("ParseCatalogue picked the language %q; the kit picks %q", got.Language, expect.Language)
			}
			if !reflect.DeepEqual(offers, expect.Kinds) {
				t.Errorf("ReasonsFor offers %+v; the kit offers %+v", offers, expect.Kinds)
			}
		}
	})
}

// reportsInput is a report anyone can read, as the kit signs it.
type reportsInput struct {
	Event json.RawMessage `json:"event"`
}

// reportsExpect is what the kit reads a report as: the report, or the error it refuses it with.
type reportsExpect struct {
	Report  *publicReport `json:"report"`
	Refused string        `json:"refused"`
}

// publicReport is a NIP-56 report as the kit reads it: its category, what the reporter wrote, what it's about, and
// the tags it doesn't read as any of those, in their order.
type publicReport struct {
	Category string       `json:"category"`
	Comment  string       `json:"comment"`
	Tags     [][]string   `json:"tags"`
	Target   reportTarget `json:"target"`
}

// reportTarget is what a report is about, as the kit names it: a person, an event, an address or a blob, with what
// holds a blob and the server that keeps it when the report names them; each value empty when it gives none.
type reportTarget struct {
	Address string `json:"address"`
	Event   string `json:"event"`
	Person  string `json:"person"`
	Server  string `json:"server"`
	SHA256  string `json:"sha256"`
	Type    string `json:"type"`
}

// targetTypes are the kit's names for each kind of subject a report is about.
var targetTypes = map[intake.SubjectKind]string{intake.Person: "person", intake.Message: "event",
	intake.Item: "address", intake.Media: "blob"}

// reportRefusals are ParseReport's refusals of the reports the kit refuses, by the kit's names for them.
var reportRefusals = map[string]error{"malformed-event": intake.Malformed, "invalid-key": intake.BadKey,
	"invalid-event-id": intake.BadEventID, "unexpected-kind": intake.NotAReport}

// ParseReport reads each report anyone can read as the kit reads it: in the same category, about the same subject,
// with what holds a blob and the server it's on, and leaving the same tags unread; and refuses each report the kit
// refuses, for the same fault. Each comes signed, as the kit signs it. The kit has written the area, so a run without
// it fails.
func TestReportsVectors(t *testing.T) {
	vectors.Require(t, "reports").Run(t, func(t *testing.T, c vectors.Case) {
		var input reportsInput
		var expect reportsExpect
		c.Decode(t, &input, &expect)
		event, err := nostr.ParseEvent(input.Event)
		if err != nil {
			t.Fatalf("its event doesn't read as a signed event: %v", err)
		}
		if err := event.Verify(); err != nil {
			t.Fatalf("its event doesn't verify: %v", err)
		}
		got, err := intake.ParseReport(event)
		switch {
		case expect.Report == nil:
			want, isKnown := reportRefusals[expect.Refused]
			if !isKnown {
				t.Fatalf("the kit refuses the report as %q, which this test doesn't know", expect.Refused)
			}
			if !errors.Is(err, want) {
				t.Fatalf("ParseReport = %v; the kit refuses it as %s, so want %v", err, expect.Refused, want)
			}
		case err != nil:
			t.Fatalf("ParseReport: %v; the kit reads the report", err)
		default:
			read := publicReport{Category: got.Category, Comment: got.Details, Tags: got.Tags,
				Target: reportTarget{Address: got.Subject.Address, Event: got.Subject.Event, Person: got.Subject.Person,
					Server: got.Subject.Server, SHA256: got.Subject.SHA256, Type: targetTypes[got.Subject.Kind]}}
			if read.Tags == nil {
				read.Tags = [][]string{}
			}
			if !reflect.DeepEqual(read, *expect.Report) {
				t.Fatalf("ParseReport read %+v; the kit reads %+v", read, *expect.Report)
			}
		}
	})
}

// rumorInput is a report as the kit seals it to an operator: a rumor, unsigned, with its ID.
type rumorInput struct {
	Rumor json.RawMessage `json:"rumor"`
}

// rumorReport is a report sealed to an operator as the kit reads it: its ID, its ticket number and record digest,
// the catalogue's reason, NIP-56's category, its subject, what the reporter wrote and when, the answers to what the
// reason asks, and its evidence.
type rumorReport struct {
	Category  string          `json:"category"`
	Contact   string          `json:"contact"`
	CreatedAt int64           `json:"createdAt"`
	Details   string          `json:"details"`
	Digest    string          `json:"digest"`
	Evidence  []rumorEvidence `json:"evidence"`
	Links     []string        `json:"links"`
	OnBehalf  bool            `json:"onBehalf"`
	Reason    string          `json:"reason"`
	Report    string          `json:"report"`
	Subject   rumorSubject    `json:"subject"`
	Ticket    string          `json:"ticket"`
}

// rumorSubject is what a sealed report is about, as the kit reads it: each value empty when it gives none.
type rumorSubject struct {
	Address string `json:"address"`
	Event   string `json:"event"`
	Kind    string `json:"kind"`
	Person  string `json:"person"`
	Server  string `json:"server"`
	SHA256  string `json:"sha256"`
}

// rumorEvidence is one piece of a report's evidence, as the kit reads it: a message's proof in base64.
type rumorEvidence struct {
	ID    string `json:"id"`
	Kind  string `json:"kind"`
	Proof string `json:"proof"`
	URL   string `json:"url"`
}

// rumorOf is a report as ParseReport reads it, written as the kit reads one.
func rumorOf(report intake.Report) rumorReport {
	read := rumorReport{Category: report.Category, Contact: report.Contact, CreatedAt: report.Created.Unix(),
		Details: report.Details, Digest: report.RecordDigest(), Evidence: []rumorEvidence{}, Links: report.Links,
		OnBehalf: report.OnBehalf, Reason: report.Reason, Report: report.ID,
		Subject: rumorSubject{Address: report.Subject.Address, Event: report.Subject.Event,
			Kind: string(report.Subject.Kind), Person: report.Subject.Person, Server: report.Subject.Server,
			SHA256: report.Subject.SHA256},
		Ticket: cases.TicketNumberOf(report.ID).String()}
	if read.Links == nil {
		read.Links = []string{}
	}
	for _, piece := range report.Evidence {
		proof := ""
		if piece.Proof != nil {
			proof = base64.StdEncoding.EncodeToString(piece.Proof)
		}
		read.Evidence = append(read.Evidence, rumorEvidence{ID: piece.ID, Kind: string(piece.Kind), Proof: proof,
			URL: piece.URL})
	}
	return read
}

// ParseReport reads each report the kit seals to an operator as the kit reads it: the case's fields, its subject
// with what holds a photo, and the answers and evidence the reporter gave; and the ticket number and record digest
// the reporter's device works out from it, which the operator's acknowledgement carries. The kit has written the area,
// so a run without it fails.
func TestReportRumorsVectors(t *testing.T) {
	vectors.Require(t, "report-rumors").Run(t, func(t *testing.T, c vectors.Case) {
		var input rumorInput
		var expect rumorReport
		c.Decode(t, &input, &expect)
		rumor, err := nostr.ParseRumor(input.Rumor)
		if err != nil {
			t.Fatalf("its rumor doesn't read as an unsigned event with its own ID: %v", err)
		}
		got, err := intake.ParseReport(rumor)
		if err != nil {
			t.Fatalf("ParseReport: %v; the kit reads the report", err)
		}
		if read := rumorOf(got); !reflect.DeepEqual(read, expect) {
			t.Fatalf("ParseReport read %+v; the kit reads %+v", read, expect)
		}
	})
}

// digestInput is a report as the reporter's device filed it, whose record digest the device works out.
type digestInput struct {
	Rule   string      `json:"rule"`
	Report filedReport `json:"report"`
}

// filedReport is a report as the reporter's device keeps it: its creation date in seconds since 1970, with a
// fraction, and its subject and evidence as the device names them, of which a record keeps only the subject's kind
// and how many pieces of evidence there are.
type filedReport struct {
	Answers      filedAnswers    `json:"answers"`
	CreationDate float64         `json:"creationDate"`
	Details      string          `json:"details"`
	Evidence     []rumorEvidence `json:"evidence"`
	ID           string          `json:"id"`
	ReasonID     string          `json:"reasonID"`
	Subject      filedSubject    `json:"subject"`
}

// filedAnswers are the reporter's answers to what the reason asks.
type filedAnswers struct {
	Contact    string   `json:"contact"`
	IsOnBehalf *bool    `json:"isOnBehalf"`
	Links      []string `json:"links"`
}

// filedSubject is a report's subject as the device names it, by its own identifiers.
type filedSubject struct {
	Context   string `json:"context"`
	Kind      string `json:"kind"`
	Owner     string `json:"owner"`
	SubjectID string `json:"subjectID"`
}

// digestExpect is the report's canonical record and its digest, as the device works them out.
type digestExpect struct {
	Digest string `json:"digest"`
	Record string `json:"record"`
}

// asRecorded is a filed report as intake reads the same report from its event: in whole seconds, as created_at gives
// them, with each piece of its evidence of its kind.
func asRecorded(t *testing.T, filed filedReport) intake.Report {
	t.Helper()
	seconds, fraction := math.Modf(filed.CreationDate)
	if fraction < 0 {
		seconds, fraction = seconds-1, fraction+1
	}
	report := intake.Report{ID: filed.ID, Reason: filed.ReasonID,
		Subject: intake.Subject{Kind: intake.SubjectKind(filed.Subject.Kind)}, Details: filed.Details,
		Created:  time.Unix(int64(seconds), int64(fraction*1e9)).UTC(),
		OnBehalf: filed.Answers.IsOnBehalf != nil && *filed.Answers.IsOnBehalf, Contact: filed.Answers.Contact,
		Links: filed.Answers.Links}
	for _, piece := range filed.Evidence {
		proof, err := base64.StdEncoding.DecodeString(piece.Proof)
		if err != nil {
			t.Fatalf("a piece of evidence's proof: %v", err)
		}
		if piece.Kind != string(intake.EvidenceMessage) {
			proof = nil
		}
		report.Evidence = append(report.Evidence, intake.Evidence{Kind: intake.EvidenceKind(piece.Kind), ID: piece.ID,
			Proof: proof, URL: piece.URL})
	}
	return report
}

// RecordDigest is the digest the reporter's device works out from the report it filed, so the device takes the
// operator's acknowledgement as one of the report it sent: over the date in whole seconds, rounded down and none
// before 1970, the text as it was typed, and of the subject and the evidence only the subject's kind and how many
// pieces there are. The tickets area's other rules are relay/cases' to check. The kit has written the area, so a run
// without it fails.
func TestRecordDigestVectors(t *testing.T) {
	area := vectors.Require(t, "tickets").Where(t, "rule", "digest", "number", "reading", "move")
	area.Run(t, func(t *testing.T, c vectors.Case) {
		var input digestInput
		var expect digestExpect
		c.Decode(t, &input, &expect)
		if got := asRecorded(t, input.Report).RecordDigest(); got != expect.Digest {
			t.Fatalf("RecordDigest = %s; the device works out %s, over the record %s", got, expect.Digest,
				expect.Record)
		}
	})
}
