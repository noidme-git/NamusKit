package push_test

import (
	"reflect"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/push"
)

func TestTheListingsSet(t *testing.T) {
	got := readSet(t, listingsFile)
	conversation := func(name, class, locKey string) push.Template {
		return push.Template{Name: name, Class: class, Flag: class, Push: push.PushAlert, LocKey: locKey,
			Thread: asked, Collapse: asked, Lifetime: span(7 * 24 * time.Hour), Priority: 10, Sound: true}
	}
	expiring := alert("listing.expiring", "listing", "listing", "push.listing.expiring", "listings", asked, 24*time.Hour)
	expiring.Off = true
	match := alert("area.match", "alert", "alert", "push.area.match", "alerts", asked, 24*time.Hour)
	match.Priority = 5
	match.Values = []push.Value{{Key: "watch", Kind: push.ValueID}, {Key: "count", Kind: push.ValueCount}}
	want := push.TemplateSet{V: 1,
		Templates: []push.Template{
			conversation("chat.message", "message", "push.chat.message"),
			conversation("chat.offer", "offer", "push.chat.offer"),
			alert("listing.decision", "listing", "listing", "push.listing.decision", "listings", asked, 7*24*time.Hour),
			expiring,
			match,
		},
		Limits: push.ClassLimits{
			Buckets: []push.Bucket{
				{Name: "pass.message", Scope: push.ScopePass, Burst: 5, Refill: 1, Per: span(time.Minute)},
				{Name: "pass.offer", Scope: push.ScopePass, Burst: 10, Refill: 10, Per: span(time.Hour)},
				{Name: "pass.listing", Scope: push.ScopePass, Burst: 10, Refill: 10, Per: span(24 * time.Hour)},
				{Name: "pass.alert", Scope: push.ScopePass, Burst: 12, Refill: 12, Per: span(time.Hour)},
				{Name: "device.alerts", Scope: push.ScopeDevice, Burst: 90, Refill: 90, Per: span(time.Hour)},
			},
			Classes: []push.ClassLimit{
				{Class: "message", Buckets: []string{"pass.message", "device.alerts"}},
				{Class: "offer", Buckets: []string{"pass.offer", "device.alerts"}},
				{Class: "listing", Buckets: []string{"pass.listing", "device.alerts"}},
				{Class: "alert", Buckets: []string{"pass.alert", "device.alerts"}},
			},
		},
	}
	for index := range max(len(got.Templates), len(want.Templates)) {
		if index >= len(got.Templates) || index >= len(want.Templates) ||
			!reflect.DeepEqual(got.Templates[index], want.Templates[index]) {
			t.Errorf("template %d differs", index)
		}
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("the set differs:\ngot %+v\nwant %+v", got.Limits, want.Limits)
	}
}
