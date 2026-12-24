package plans_test

import (
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/plans"
)

func TestAHoldQuarantinesItsPhotos(t *testing.T) {
	ticket := reportTicket()
	tests := []struct {
		name string
		in   plans.Instance
		want string
	}{
		{"behind a cache", fullInstance(), planJSON(ticket, "spam.repeat",
			`{"kind":"deny","bans":[{"type":"held","value":"`+sampleEventID+`"},{"type":"hash","value":"`+
				sampleBlob+`"},{"type":"hash","value":"`+otherBlob+`"}]}`,
			`{"kind":"hold","events":`+list(sampleEventID)+`}`,
			`{"kind":"delete-events","events":`+list(sampleEventID)+`}`,
			`{"kind":"purge-cache","urls":`+list(sampleURL, otherURL)+`}`,
			`{"kind":"label","label":"held","namespace":"`+sampleSpace+`","events":`+list(sampleEventID)+`}`,
			`{"kind":"move","to":"held"}`)},
		{"with no cache", plans.Instance{Modules: []plans.Module{plans.ModulePolicy}}, planJSON(ticket,
			"spam.repeat",
			`{"kind":"deny","bans":[{"type":"held","value":"`+sampleEventID+`"},{"type":"hash","value":"`+
				sampleBlob+`"},{"type":"hash","value":"`+otherBlob+`"}]}`,
			`{"kind":"hold","events":`+list(sampleEventID)+`}`,
			`{"kind":"delete-events","events":`+list(sampleEventID)+`}`,
			`{"kind":"move","to":"held"}`)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			plan, err := plans.Hold{Case: heldCase(true), Events: []string{sampleEventID}, Photos: photos()}.
				Plan(test.in)
			if err != nil {
				t.Fatalf("Plan: %v", err)
			}
			written, err := json.Marshal(plan)
			if err != nil || string(written) != test.want {
				t.Errorf("Plan:\n got %s, %v\nwant %s", written, err, test.want)
			}
		})
	}
}

func TestAnApprovalLiftsItsHoldsQuarantine(t *testing.T) {
	held := []string{sampleEventID}
	hold, err := plans.Hold{Case: heldCase(false), Events: held, Photos: photos()}.Plan(fullInstance())
	if err != nil {
		t.Fatalf("Hold: %v", err)
	}
	approval, err := plans.Approval{Case: heldCase(false), Events: held, Photos: photos()}.Plan(fullInstance())
	if err != nil {
		t.Fatalf("Approval: %v", err)
	}
	deny := slices.IndexFunc(hold.Steps, func(s plans.Step) bool { return s.Kind == plans.KindDeny })
	undeny := slices.IndexFunc(approval.Steps, func(s plans.Step) bool { return s.Kind == plans.KindUndeny })
	if deny != 0 || undeny != 0 {
		t.Fatalf("deny at %d, undeny at %d; want each first", deny, undeny)
	}
	if got, want := approval.Steps[undeny].Bans, hold.Steps[deny].Bans; !reflect.DeepEqual(got, want) {
		t.Errorf("the approval lifts %+v; want the hold's bans %+v, its quarantined photos' too", got, want)
	}
}

func TestATakedownRemovesEveryPhotoItsHoldQuarantined(t *testing.T) {
	// The hold quarantined both photos the held listing names; another live listing names the second too, which may
	// be another seller's. The takedown removes both, so the quarantine ends with the case's decision.
	held := []string{sampleEventID}
	hold, err := plans.Hold{Case: heldCase(false), Events: held, Photos: photos()}.Plan(fullInstance())
	if err != nil {
		t.Fatalf("Hold: %v", err)
	}
	quarantined := photos()
	for at := range quarantined {
		quarantined[at].Quarantined = true
	}
	takedown, err := plans.Takedown{Case: heldCase(false), Held: held, Photos: quarantined}.Plan(fullInstance())
	if err != nil {
		t.Fatalf("Takedown: %v", err)
	}
	for _, ban := range hold.Steps[0].Bans {
		if ban.Type != bans.Hash {
			continue
		}
		for _, kind := range []plans.Kind{plans.KindDeny, plans.KindSeal, plans.KindDeleteBlobs, plans.KindEvict} {
			removes := func(s plans.Step) bool { return s.Kind == kind && names(s, ban.Value) }
			if !slices.ContainsFunc(takedown.Steps, removes) {
				t.Errorf("the takedown's %s leaves out %s, which the hold quarantined; want it removed", kind,
					ban.Value)
			}
		}
	}
	purge := slices.IndexFunc(takedown.Steps, func(s plans.Step) bool { return s.Kind == plans.KindPurgeCache })
	if at := purge; at < 0 || !slices.Equal(takedown.Steps[at].URLs, []string{sampleURL, otherURL}) {
		t.Errorf("the takedown purges at step %d; want both quarantined photos' links", at)
	}
	if slices.ContainsFunc(takedown.Steps, func(s plans.Step) bool { return s.Kind == plans.KindUndeny }) {
		t.Errorf("the takedown lifts a ban; it lifts none, so it never ends another case's")
	}
}

func TestABlobsTakedownRemovesTheOtherPhotosItsHoldQuarantined(t *testing.T) {
	// The hold of a blob's case quarantined another photo, which another live event names too: it goes with the
	// blob, after it.
	blob := cases.Subject{Type: cases.SubjectBlob, Value: sampleBlob}
	ticket := reportTicket()
	plan, err := plans.Takedown{Case: reportCase(blob, false), Photos: []plans.Photo{
		{Hash: otherBlob, URLs: []string{otherURL}, NamedElsewhere: true, Quarantined: true},
		{Hash: sampleBlob, URLs: []string{sampleURL}}}}.Plan(fullInstance())
	if err != nil {
		t.Fatalf("Plan: %v", err)
	}
	want := planJSON(ticket, "spam.repeat",
		`{"kind":"deny","bans":[{"type":"hash","value":"`+sampleBlob+`"},{"type":"hash","value":"`+otherBlob+`"}]}`,
		`{"kind":"seal","ticket":"`+ticket+`","blobs":`+list(sampleBlob, otherBlob)+`}`,
		`{"kind":"delete-blobs","blobs":`+list(sampleBlob, otherBlob)+`}`,
		`{"kind":"purge-cache","urls":`+list(sampleURL, otherURL)+`}`,
		`{"kind":"evict","blobs":`+list(sampleBlob, otherBlob)+`}`,
		moveDecided)
	written, err := json.Marshal(plan)
	if err != nil || string(written) != want {
		t.Errorf("Plan:\n got %s, %v\nwant %s", written, err, want)
	}
}

// names reports whether step names the blob hash, among its blobs or its bans of a hash.
func names(step plans.Step, hash string) bool {
	return slices.Contains(step.Blobs, hash) ||
		slices.ContainsFunc(step.Bans, func(ban plans.Ban) bool { return ban.Type == bans.Hash && ban.Value == hash })
}

func TestAQuarantineRefuses(t *testing.T) {
	held := []string{sampleEventID}
	tests := []struct {
		name    string
		planner interface {
			Plan(plans.Instance) (plans.Plan, error)
		}
		want error
	}{
		{"a photo's hash that isn't one", plans.Hold{Case: heldCase(false), Events: held,
			Photos: []plans.Photo{{Hash: "x", URLs: []string{sampleURL}}}}, plans.ErrValue},
		{"a photo's link that isn't one", plans.Hold{Case: heldCase(false), Events: held,
			Photos: []plans.Photo{{Hash: sampleBlob, URLs: []string{"ftp://cdn.example.org/a"}}}}, plans.ErrValue},
		{"a photo given twice", plans.Hold{Case: heldCase(false), Events: held,
			Photos: []plans.Photo{{Hash: sampleBlob, URLs: []string{sampleURL}}, {Hash: sampleBlob,
				URLs: []string{sampleURL}}}}, plans.ErrPhoto},
		{"a photo with no link, behind a cache", plans.Hold{Case: heldCase(false), Events: held,
			Photos: []plans.Photo{{Hash: sampleBlob}}}, plans.ErrNoLink},
		{"an approval's photo that isn't one", plans.Approval{Case: heldCase(false), Events: held,
			Photos: []plans.Photo{{Hash: "x"}}}, plans.ErrValue},
		{"an approval's photo given twice", plans.Approval{Case: heldCase(false), Events: held,
			Photos: []plans.Photo{{Hash: sampleBlob}, {Hash: sampleBlob}}}, plans.ErrPhoto},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			plan, err := test.planner.Plan(fullInstance())
			if !errors.Is(err, test.want) {
				t.Errorf("Plan = %+v, %v; want %v", plan, err, test.want)
			}
		})
	}
}
