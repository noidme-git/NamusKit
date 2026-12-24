package holds_test

import (
	"encoding/json"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/holds"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// author is NIP-19's sample key, standing for the key that posted the held listing, and authorAddress the
// listing's address.
const (
	author        = "7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e"
	authorAddress = "30402:" + author + ":listing-1"
)

// filingTable names the filing's clock: due two hours after the removal. The class and its time are made up: an
// operator's page sets them with counsel.
func filingTable() cases.Table {
	return cases.Table{"filing.protected": {ResolveWithin: 2 * time.Hour}}
}

// protectedCase is a report under the protected class about the listing, held at once and then decided: as it
// stood when its takedown was planned, and as it stands once the takedown ran. reporter is the sealed reference to
// how to reach the reporter, empty for one who stayed unknown.
func protectedCase(reporter cases.SealedRef) (planned, removed cases.Case) {
	planned = cases.Case{ID: "report-protected-1", Kind: cases.Report,
		Subject: cases.Subject{Type: cases.SubjectEvent, Value: listing}, Reason: "reason.pinned",
		Class: "class.protected", Reporter: reporter, Evidence: []cases.SealedRef{"sealed:evidence-1"},
		Trail: []cases.Step{{State: cases.Received, At: now}, {State: cases.Acknowledged, At: now.Add(time.Minute)},
			{State: cases.Held, At: now.Add(time.Minute)}}}
	removed = planned
	removed.Trail = append(append([]cases.Step(nil), planned.Trail...),
		cases.Step{State: cases.Decided, At: now.Add(90 * time.Minute)})
	return planned, removed
}

// takedownOf is the takedown that removed the planned case's listing, its photos and its held copy.
func takedownOf(planned cases.Case) plans.Takedown {
	return plans.Takedown{Case: planned, Author: author, Address: authorAddress, Photos: listingPhotos(),
		Held: []string{listing}}
}

func TestAFilingPackagesTheCaseHashesTimesAndSourceKey(t *testing.T) {
	planned, removed := protectedCase("sealed:reporter-1")
	filing, err := holds.FilingOf(removed, takedownOf(planned), "filing.protected", filingTable())
	if err != nil {
		t.Fatalf("FilingOf: %v", err)
	}
	written, err := json.Marshal(filing)
	if err != nil {
		t.Fatalf("Marshal: %v", err)
	}
	want := `{"ticket":"` + cases.TicketNumberOf("report-protected-1").String() + `","class":"class.protected",` +
		`"reason":"reason.pinned","subject":{"type":"event","value":"` + listing + `"},"source":"` + author + `",` +
		`"events":["` + listing + `"],"addresses":["` + authorAddress + `"],` +
		`"blobs":["` + photoHash + `","` + otherPhotoHash + `"],` +
		`"opened":1800000000,"held":1800000060,"removed":1800005400,"due":1800012600}`
	if string(written) != want {
		t.Errorf("Marshal:\n got %s\nwant %s", written, want)
	}
}

func TestAnAnonymousReporterNeverAppearsInAFiling(t *testing.T) {
	for _, reporter := range []cases.SealedRef{"", "sealed:reporter-1"} {
		planned, removed := protectedCase(reporter)
		filing, err := holds.FilingOf(removed, takedownOf(planned), "filing.protected", filingTable())
		if err != nil {
			t.Fatalf("FilingOf: %v", err)
		}
		written, err := json.Marshal(filing)
		if err != nil {
			t.Fatalf("Marshal: %v", err)
		}
		for _, never := range []string{"reporter", "sealed:"} {
			if strings.Contains(string(written), never) {
				t.Errorf("reporter %q: the filing %s names %q; a filing never names the reporter, or what they gave",
					reporter, written, never)
			}
		}
	}
}

func TestAFilingsClockComesFromTheTable(t *testing.T) {
	planned, removed := protectedCase("")
	tests := []struct {
		name  string
		class string
		table cases.Table
		due   time.Time
		err   error
	}{
		{"the class's resolution, from the removal", "filing.protected", filingTable(),
			now.Add(90*time.Minute + 2*time.Hour), nil},
		{"no class asks for no clock", "", filingTable(), time.Time{}, nil},
		{"a class the table doesn't name", "filing.other", filingTable(), time.Time{}, holds.ErrNoClock},
		{"an empty table", "filing.protected", nil, time.Time{}, holds.ErrNoClock},
		{"a class that promises only an acknowledgement", "filing.protected",
			cases.Table{"filing.protected": {AcknowledgeWithin: time.Hour}}, time.Time{}, holds.ErrNoClock},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			filing, err := holds.FilingOf(removed, takedownOf(planned), test.class, test.table)
			if !errors.Is(err, test.err) || err == nil && !filing.Due.Equal(test.due) {
				t.Errorf("FilingOf = due %v, %v; want %v, %v", filing.Due, err, test.due, test.err)
			}
		})
	}
}

func TestAFilingRefusesACaseItsTakedownDidntDecide(t *testing.T) {
	planned, removed := protectedCase("")
	other := takedownOf(planned)
	other.Case.ID = "report-other"
	tests := []struct {
		name     string
		c        cases.Case
		takedown plans.Takedown
	}{
		{"a case still held", planned, takedownOf(planned)},
		{"another case's takedown", removed, other},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			filing, err := holds.FilingOf(test.c, test.takedown, "filing.protected", filingTable())
			if !errors.Is(err, holds.ErrNotRemoved) {
				t.Errorf("FilingOf = %+v, %v; want %v", filing, err, holds.ErrNotRemoved)
			}
		})
	}
}
