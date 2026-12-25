package intake_test

import (
	"bytes"
	"context"
	"errors"
	"strconv"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// errTaken is the fake case store's refusal of a case whose ticket number another case holds, as the case journal's
// ErrDuplicate is.
var errTaken = errors.New("fake case store: the number is taken")

// caseStore is a fake intake.Cases: it opens a case as the case journal does, with cases.Open at its clock's time and
// its table, and keeps it under its ticket number.
type caseStore struct {
	now      func() time.Time
	table    cases.Table
	byNumber map[cases.TicketNumber]cases.Case
	opened   []cases.TicketNumber // in the order they opened
	finds    int
	fail     error // when set, Open and Find fail with it
}

func newCaseStore(now func() time.Time) *caseStore {
	return &caseStore{now: now, byNumber: map[cases.TicketNumber]cases.Case{}}
}

func (s *caseStore) Open(ctx context.Context, c cases.Case) (cases.Case, error) {
	if s.fail != nil {
		return cases.Case{}, s.fail
	}
	number := cases.TicketNumberOf(c.ID)
	if _, taken := s.byNumber[number]; taken {
		return cases.Case{}, errTaken
	}
	opened, err := cases.Open(c, s.now(), s.table)
	if err != nil {
		return cases.Case{}, err
	}
	s.byNumber[number] = opened
	s.opened = append(s.opened, number)
	return opened, nil
}

func (s *caseStore) Find(ctx context.Context, n cases.TicketNumber) (cases.Case, bool, error) {
	s.finds++
	if s.fail != nil {
		return cases.Case{}, false, s.fail
	}
	c, found := s.byNumber[n]
	return c, found, nil
}

// only returns the one case the store holds, and fails the test when it holds another count.
func (s *caseStore) only(t *testing.T) cases.Case {
	t.Helper()
	if len(s.opened) != 1 {
		t.Fatalf("the store holds %d cases; want 1", len(s.opened))
	}
	return s.byNumber[s.opened[0]]
}

// piece is what the fake sealed store keeps under one reference.
type piece struct {
	kind string
	data []byte
}

// materialStore is a fake intake.Material: it keeps each piece under a reference of its own, m1, m2 and on.
type materialStore struct {
	kept  map[cases.SealedRef]piece
	order []cases.SealedRef
	reads []cases.TicketNumber // the case each read was for
	fail  error                // when set, Keep and Read fail with it
}

func newMaterialStore() *materialStore {
	return &materialStore{kept: map[cases.SealedRef]piece{}}
}

func (m *materialStore) Keep(ctx context.Context, kind string, data []byte) (cases.SealedRef, error) {
	if m.fail != nil {
		return "", m.fail
	}
	ref := cases.SealedRef("m" + strconv.Itoa(len(m.order)+1))
	m.kept[ref] = piece{kind: kind, data: bytes.Clone(data)}
	m.order = append(m.order, ref)
	return ref, nil
}

func (m *materialStore) Read(ctx context.Context, ref cases.SealedRef, n cases.TicketNumber) ([]byte, error) {
	if m.fail != nil {
		return nil, m.fail
	}
	m.reads = append(m.reads, n)
	kept, found := m.kept[ref]
	if !found {
		return nil, errors.New("fake sealed store: no such piece")
	}
	return bytes.Clone(kept.data), nil
}

// kinds are the kinds of the pieces the store keeps, in the order it kept them.
func (m *materialStore) kinds() []string {
	kinds := make([]string, 0, len(m.order))
	for _, ref := range m.order {
		kinds = append(kinds, m.kept[ref].kind)
	}
	return kinds
}

// oneReport is the material one report for a reason that isn't anonymous keeps: the report, then its reporter.
var oneReport = []string{intake.ReportMaterial, intake.ReporterMaterial}

// The keys the tests use: the operator's report key, the person who reports, and the seller they report.
var (
	reportKey = testMailbox("report key")
	reporter  = testMailbox("reporter")
	seller    = testMailbox("seller").PublicKey()
	// reporterSigner is the reporter's key as a signer, for the reports they publish.
	reporterSigner = nostrtest.NewSigner("reporter")
)

// start is when every test's clock starts.
var start = time.Date(2027, 1, 15, 9, 30, 0, 0, time.UTC)

// testMailbox is the mailbox of the key seed works out, recording no calls, which dates each seal and wrap it makes
// up to wrap's default spread before start. It seals text of up to 1 MiB, past NIP-44's usual 65,535 bytes, as a
// reporter's device must to send a report with as much evidence as an intake takes by default.
func testMailbox(seed string) *contracttest.Mailbox {
	return contracttest.NewMailbox(seed, nil, func() time.Time { return start }, wrap.Options{MaxSealed: 1 << 20})
}

// testCatalogue is the operator's catalogue the tests report against: scam, for items and messages, on the standard
// clock; and harm, for every kind of subject, on the urgent clock.
func testCatalogue() intake.Catalogue {
	return intake.Catalogue{
		Version:  1,
		Language: "en",
		Reasons: []intake.Reason{
			{ID: "scam", Title: "Scam", Subjects: []intake.SubjectKind{intake.Item, intake.Message}, ClockID: "standard"},
			{ID: "harm", Title: "Harm", ClockID: "urgent",
				Subjects: []intake.SubjectKind{intake.Person, intake.Item, intake.Message, intake.Media}},
		},
		Clocks: []intake.Clock{
			{ID: "urgent", AcknowledgeWithin: time.Hour, ResolveWithin: 24 * time.Hour},
			{ID: "standard", AcknowledgeWithin: 24 * time.Hour, ResolveWithin: 15 * 24 * time.Hour},
		},
	}
}

// fixture is an intake with fakes behind it, on a manual clock.
type fixture struct {
	clock    *testkit.ManualClock
	cases    *caseStore
	material *materialStore
	intake   *intake.Intake
}

// newFixture makes an intake on the test catalogue, with each change made to its options first.
func newFixture(t *testing.T, changes ...func(*intake.Options)) *fixture {
	t.Helper()
	clock := testkit.NewManualClock(start)
	f := &fixture{clock: clock, cases: newCaseStore(clock.Now), material: newMaterialStore()}
	options := f.options()
	for _, change := range changes {
		change(&options)
	}
	in, err := intake.New(options)
	if err != nil {
		t.Fatal(err)
	}
	f.intake = in
	return f
}

// options are an intake's options on the fixture's stores and clock, the test catalogue and the kits' limits.
func (f *fixture) options() intake.Options {
	return intake.Options{Mailbox: reportKey, Catalogue: testCatalogue, Cases: f.cases, Material: f.material,
		Now: f.clock.Now, Limits: intake.DefaultLimits(), Random: testkit.Random("intake")}
}

// itemReport is the reporter's report, under id, about the seller's bicycle, for scam.
func itemReport(id string) nostr.Event {
	return nostr.Event{
		CreatedAt: 1_800_000_000,
		Kind:      intake.KindReport,
		Tags: [][]string{
			{"a", "30402:" + seller + ":bicycle", "spam"}, {"p", seller}, {"reason", "scam"}, {"report", id},
		},
		Content: "Asked me to pay outside the app",
	}
}

// reportOn is the reporter's report, under id, about the seller's item whose d tag is d, for scam.
func reportOn(id, d string) nostr.Event {
	return withTags(itemReport(id), []string{"a", "30402:" + seller + ":" + d}, []string{"p", seller},
		[]string{"reason", "scam"}, []string{"report", id})
}

// withTags is event with its tags replaced.
func withTags(event nostr.Event, tags ...[]string) nostr.Event {
	event.Tags = tags
	return event
}

// wrapped is rumor wrapped by the reporter to the report key.
func wrapped(t *testing.T, rumor nostr.Event) nostr.Event {
	t.Helper()
	return wrappedBy(t, reporter, rumor)
}

// wrappedBy is rumor wrapped by from to the report key.
func wrappedBy(t *testing.T, from *contracttest.Mailbox, rumor nostr.Event) nostr.Event {
	t.Helper()
	wrap, err := from.Wrap(context.Background(), rumor, reportKey.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	return wrap
}

// asRumor is event as the report key's mailbox gives it: by the reporter, with the ID its fields give, unsigned.
func asRumor(event nostr.Event) nostr.Event {
	event.PubKey, event.Sig = reporter.PublicKey(), ""
	event.ID = event.ComputeID()
	return event
}

// signed is event signed by the reporter's key, as a public report is.
func signed(t *testing.T, event nostr.Event) nostr.Event {
	t.Helper()
	signedEvent, err := reporterSigner.Sign(context.Background(), event)
	if err != nil {
		t.Fatal(err)
	}
	return signedEvent
}

// jsonOf is event's JSON, as the record of a report is kept.
func jsonOf(event nostr.Event) []byte {
	data, _ := event.MarshalJSON()
	return data
}
