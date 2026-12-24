package push_test

import (
	"os"
	"reflect"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/push"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The neutral template sets, beside the other templates.
const (
	messagingFile = "../templates/push/messaging.json"
	listingsFile  = "../templates/push/listings.json"
)

// readSet reads a template set from its file, or fails.
func readSet(t *testing.T, file string) push.TemplateSet {
	t.Helper()
	data, err := os.ReadFile(file)
	if err != nil {
		t.Fatal(err)
	}
	set, err := push.ParseTemplateSet(data)
	if err != nil {
		t.Fatal(err)
	}
	return set
}

// alert is an alert template with a sound and a server's thread, as most of the messaging set's are.
func alert(name, class, flag, locKey, thread string, collapse push.IDRule, lifetime time.Duration) push.Template {
	return push.Template{Name: name, Class: class, Flag: flag, Push: push.PushAlert, LocKey: locKey,
		Thread: push.IDRule{Rule: push.RuleServer, ID: thread}, Collapse: collapse, Lifetime: span(lifetime),
		Priority: 10, Sound: true}
}

// asked is the rule that takes the ID a request asks for.
var asked = push.IDRule{Rule: push.RuleAsked}

// safetyAlert is one of the safety alerts: each wakes the app's service as it's shown, is collapsed by the notice
// it belongs to, and keeps for two days; it has a sound unless it's passive.
func safetyAlert(kind, class string) push.Template {
	return push.Template{Name: "safety." + kind, Class: class, Flag: "safety", Push: push.PushAlert,
		LocKey: "push.safety." + kind, Thread: push.IDRule{Rule: push.RuleServer, ID: "safety"},
		Collapse: push.IDRule{Rule: push.RuleAsked, Prefix: "safety-"}, Lifetime: span(48 * time.Hour), Priority: 10,
		Sound: true, ContentAvailable: true}
}

func TestTheMessagingSet(t *testing.T) {
	got := readSet(t, messagingFile)
	media := func(name, locKey string) push.Template {
		return alert(name, "media", "media", locKey, "media", asked, 48*time.Hour)
	}
	arrived, left := safetyAlert("arrived", "safety"), safetyAlert("left", "safety")
	arrived.MutableContent, left.MutableContent = true, true
	taken, checkedIn := safetyAlert("taken", "safety"), safetyAlert("checked_in", "safety")
	taken.Sound, taken.Interruption = false, push.Passive
	checkedIn.Sound, checkedIn.Interruption = false, push.Passive
	sos := safetyAlert("sos", "sos")
	sos.Interruption = push.TimeSensitive
	want := push.TemplateSet{V: 1,
		Templates: []push.Template{
			{Name: "ring", Class: "ring", Flag: "ring", Push: push.PushVoIP, Collapse: push.IDRule{Rule: push.RuleNone},
				Lifetime: span(30 * time.Second), Priority: 10},
			media("media.photo", "push.media_waiting.photo"),
			media("media.video", "push.media_waiting.video"),
			media("media.voice", "push.media_waiting.voice"),
			media("media.pending", "push.media_send_pending"),
			alert("ringback", "ringback", "ringback", "push.ring_back", "media", asked, 6*time.Hour),
			alert("message", "message", "message", "push.message", "message",
				push.IDRule{Rule: push.RuleServer, ID: "message.latest"}, 7*24*time.Hour),
			arrived, left,
			safetyAlert("ride_start", "safety"), safetyAlert("ride_late", "safety"),
			safetyAlert("ride_arrived", "safety"), safetyAlert("ride_ended", "safety"),
			safetyAlert("plan_stopped", "safety"), safetyAlert("plan_medicine", "safety"),
			safetyAlert("plan_checkin", "safety"),
			taken, checkedIn,
			sos, safetyAlert("sos_safe", "safety"), safetyAlert("sos_coming", "safety"),
		},
	}
	if err := strict.Decode([]byte(sampleLimits), &want.Limits); err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(got.Templates, want.Templates) {
		for index := range max(len(got.Templates), len(want.Templates)) {
			if index >= len(got.Templates) || index >= len(want.Templates) ||
				!reflect.DeepEqual(got.Templates[index], want.Templates[index]) {
				t.Errorf("template %d differs", index)
			}
		}
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("the set differs from today's:\ngot %+v\nwant %+v", got.Limits, want.Limits)
	}
}
