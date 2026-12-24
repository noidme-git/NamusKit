package holds_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/holds"
)

// The protected path (SR13): a report under a class a page protects, for its pinned reason, holds its subject at
// once, whoever made it, quarantines the photos it names, and sends its case to the queue only some staff see. The
// photos are hash fixtures, never material.

func TestAProtectedReportHoldsAtOnceQuarantinesAndGoesToItsQueue(t *testing.T) {
	rules := []holds.Rule{
		{Name: "hold.crowd", Reasons: []string{"reason.fraud"}, Reporters: 3, Window: day, MinReporterAge: 7 * day},
		{Name: "hold.protected", Reasons: []string{"reason.pinned"}, Classes: []string{"class.protected"},
			Quarantine: true, Queue: "queue.officer"},
	}
	report := reportAbout(listing, "reason.pinned", "class.protected", 0, anonymous)
	rule, held := holds.Decide(report, nil, rules)
	if !held || rule.Name != "hold.protected" {
		t.Fatalf("Decide = %q, %v; want the protected rule, at once, for a reporter who stayed unknown", rule.Name,
			held)
	}
	hold, err := rule.Hold(report.Case, []string{listing}, listingPhotos(), instance())
	if err != nil {
		t.Fatalf("Hold: %v", err)
	}
	if hold.Queue != "queue.officer" {
		t.Errorf("queue %q; want the protected rule's", hold.Queue)
	}
	sameSteps(t, hold.Plan, []string{
		`{"kind":"deny","bans":[{"type":"held","value":"` + listing + `"},{"type":"hash","value":"` + photoHash +
			`"},{"type":"hash","value":"` + otherPhotoHash + `"}]}`,
		`{"kind":"hold","events":["` + listing + `"]}`,
		`{"kind":"delete-events","events":["` + listing + `"]}`,
		`{"kind":"purge-cache","urls":["` + photoURL + `","` + otherPhotoURL + `"]}`,
		`{"kind":"label","label":"held","namespace":"` + namespace + `","events":["` + listing + `"]}`,
		`{"kind":"move","to":"held"}`,
	})
}
