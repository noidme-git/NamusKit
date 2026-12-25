package main

import (
	"regexp"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/staff"
)

// The values the tests' case is known by that name a person or what they posted.
var (
	seller = nostrtest.NewSigner("seller").PublicKey()
	buyer  = nostrtest.NewSigner("buyer").PublicKey()
	device = strings.Repeat("cd", 32)
	blob   = strings.Repeat("ef", 32)
)

// sellersCase is a case about the seller's key, which the seller and the buyer own, with a device and a blob: every
// kind of value that names a person or what they posted.
func sellersCase() staff.CaseView {
	return staff.CaseView{Ticket: number, Kind: cases.Report,
		Subject: staff.Subject{Type: cases.SubjectKey, Value: seller}, Reason: "scam", Class: "standard",
		Reporter: true, Evidence: []cases.SealedRef{"ref-1"},
		Due:   staff.Due{Acknowledge: 1800086400, Resolve: 1801296000},
		Trail: []staff.TrailStep{{State: cases.Received, At: 1800000000}, {State: cases.Held, At: 1800000060}},
		Traces: staff.Traces{Owners: []string{seller, buyer}, Devices: []string{device},
			Blobs: []string{blob}},
		Queue: "market",
		Runs: []staff.Run{{Number: 1, Why: "scam", Steps: []staff.RunStep{
			{Kind: plans.KindDeny, Started: 1800000010, Done: 1800000011},
			{Kind: plans.KindMove, Started: 1800000060, Failed: 1800000061}}}}}
}

// hashed is the keyed hash a line of show's gives, by the label it starts with, the first such line, or "".
func hashed(said, label string) string {
	for line := range strings.Lines(said) {
		if fields := strings.Fields(line); len(fields) > 0 && fields[0] == label {
			return regexp.MustCompile(`<id:[0-9a-f]{8}>`).FindString(line)
		}
	}
	return ""
}

// TestShowHashesWhatNamesAPerson: show gives each value that names a person or what they posted, the subject's, its
// owners', its devices' and its blobs', as a keyed hash: the same for the same value within a run, and another the next
// run. The ticket number and the evidence's references stay as they are, as the commands take them.
func TestShowHashesWhatNamesAPerson(t *testing.T) {
	f := newFixture(t, &fakeDesk{view: sellersCase()})
	got := f.run(t, "show", number.String())
	if got.status != 0 {
		t.Fatalf("exited %d, saying %q; want 0", got.status, got.stderr)
	}
	for name, value := range map[string]string{"the seller's key": seller, "the buyer's key": buyer,
		"the device": device, "the blob": blob} {
		if strings.Contains(got.stdout, value) {
			t.Errorf("said %s as it is, want it hashed", name)
		}
	}
	subject, itsDevice, itsBlob := hashed(got.stdout, "subject"), hashed(got.stdout, "device"),
		hashed(got.stdout, "blob")
	var owners []string
	for line := range strings.Lines(got.stdout) {
		if strings.HasPrefix(line, "owner") {
			owners = append(owners, hashed(line, "owner"))
		}
	}
	if subject == "" || len(owners) != 2 || owners[0] != subject || owners[1] == subject || itsDevice == "" ||
		itsBlob == "" || itsDevice == itsBlob || itsDevice == subject || itsBlob == subject {
		t.Errorf("hashed the subject %q, the owners %q, the device %q and the blob %q; want the seller's the same "+
			"each time, and each other value another", subject, owners, itsDevice, itsBlob)
	}
	for _, kept := range []string{"ticket " + number.String(), "evidence ref-1"} {
		if !strings.Contains(normalized(got.stdout), kept) {
			t.Errorf("said %q, want %q as it is", got.stdout, kept)
		}
	}

	f.seed = "the next run"
	next := f.run(t, "show", number.String())
	if again := hashed(next.stdout, "subject"); again == "" || again == subject {
		t.Errorf("the next run hashed the subject %q, want another hash than %q", again, subject)
	}
}

// TestShowShowsOneCaseWhenAsked: show -show, which names the one case it shows, gives the case's values as they are,
// and in full.
func TestShowShowsOneCaseWhenAsked(t *testing.T) {
	ticket := number.String()
	want := "ticket " + ticket + "\n" +
		"kind report\n" +
		"subject key " + seller + "\n" +
		"reason scam\n" +
		"class standard\n" +
		"queue market\n" +
		"reporter reachable\n" +
		"due acknowledge by 2027-01-16T08:00:00Z\n" +
		"due resolve by 2027-01-30T08:00:00Z\n" +
		"trail received at 2027-01-15T08:00:00Z\n" +
		"trail held at 2027-01-15T08:01:00Z\n" +
		"evidence ref-1\n" +
		"owner " + seller + "\n" +
		"owner " + buyer + "\n" +
		"device " + device + "\n" +
		"blob " + blob + "\n" +
		"run 1 for scam: deny started 2027-01-15T08:00:10Z, done 2027-01-15T08:00:11Z; " +
		"move started 2027-01-15T08:01:00Z, failed 2027-01-15T08:01:01Z\n"
	for _, flag := range []string{"-show", "--show"} {
		f := newFixture(t, &fakeDesk{view: sellersCase()})
		got := f.run(t, "show", flag, ticket)
		if got.status != 0 || normalized(got.stdout) != normalized(want) {
			t.Errorf("with %s, exited %d, saying\n%s\nwant 0, saying\n%s", flag, got.status, got.stdout, want)
		}
	}
}

// TestTheQueueNamesNoOne: the queue gives each case by its ticket number and its subject's type alone, as the worker
// gives it, so it has no value to hash.
func TestTheQueueNamesNoOne(t *testing.T) {
	desk := &fakeDesk{queue: []staff.Queued{{Ticket: number, Kind: cases.Report, State: cases.Received,
		Subject: cases.SubjectKey, Opened: 1800000000}}}
	got := newFixture(t, desk).run(t, "queue")
	want := "ticket state kind subject reason class queue opened due\n" +
		number.String() + " received report key - - (general) 2027-01-15T08:00:00Z -"
	if got.status != 0 || normalized(got.stdout) != normalized(want) {
		t.Errorf("exited %d, saying %q; want 0, saying %q", got.status, got.stdout, want)
	}
}
