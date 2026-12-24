package budget_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// thirtyDays is the period new keys are counted over for each device.
const thirtyDays = 30 * 24 * time.Hour

// A device makes at most NewKeysPerDevice new keys, on every connection it makes: three in thirty days refuses a
// fourth for the ten days until one is back. Another device makes its own; a connection with no attestation, and so
// no device, pays nothing per device; and with no rate, a device makes any.
func TestNewKeysPerDevice(t *testing.T) {
	b, clock := newBudget(t, budget.Limits{NewKeysPerDevice: budget.Rate{Count: 3, Per: thirtyDays}})
	phone, tablet := device(t, "phone"), device(t, "tablet")
	first, second := open(t, b, home), open(t, b, nextHome)
	for index, connection := range []*budget.Connection{first, first, second} {
		if got := connection.NewKey(phone); got != (budget.Decision{}) {
			t.Fatalf("new key %d from the phone: NewKey = %+v, want it to pass", index+1, got)
		}
	}
	for _, connection := range []*budget.Connection{first, second} {
		if got := connection.NewKey(phone); !paced(got, budget.TooManyNewKeys, 10*24*time.Hour) {
			t.Errorf("a fourth from the phone: NewKey = %+v, want %s for ten days", got, budget.TooManyNewKeys)
		}
	}
	if got := first.NewKey(tablet); got != (budget.Decision{}) {
		t.Errorf("one from the tablet: NewKey = %+v, want it to pass", got)
	}
	if got := first.NewKey(""); got != (budget.Decision{}) {
		t.Errorf("one with no device: NewKey = %+v, want it to pass", got)
	}
	retry := first.NewKey(phone).Retry
	clock.Advance(retry)
	if got := second.NewKey(phone); got != (budget.Decision{}) {
		t.Errorf("one from the phone after the wait: NewKey = %+v, want it to pass", got)
	}
	if got := first.NewKey(phone); !paced(got, budget.TooManyNewKeys, 10*24*time.Hour) {
		t.Errorf("another from the phone: NewKey = %+v, want %s for ten days", got, budget.TooManyNewKeys)
	}

	t.Run("no rate", func(t *testing.T) {
		b, _ := newBudget(t, budget.Limits{})
		connection := open(t, b, home)
		for index := range 100 {
			if got := connection.NewKey(phone); got != (budget.Decision{}) {
				t.Fatalf("new key %d: NewKey = %+v, want it to pass", index+1, got)
			}
		}
	})
}

// A device writes at most Wraps.PerDevice gift wraps, whichever keys its connections logged in as: thirty an hour
// refuses a thirty-first for the two minutes until one is back. Another device writes its own, and a connection with
// no device pays nothing per device.
func TestWrapsPerDevice(t *testing.T) {
	alice, bob := key(0), key(1)
	b, clock := newBudget(t, budget.Limits{Wraps: budget.WriteLimit{Kinds: []nostr.Kind{1059},
		PerDevice: budget.Rate{Count: 30, Per: time.Hour}}})
	phone, tablet := device(t, "phone"), device(t, "tablet")
	connection := open(t, b, home)
	for index := range 30 {
		login := []string{alice, bob}[index%2]
		if got := connection.Write(wrap(index), []string{login}, phone); got != (budget.Decision{}) {
			t.Fatalf("wrap %d from the phone: Write = %+v, want it to pass", index+1, got)
		}
	}
	got := connection.Write(wrap(30), []string{bob}, phone)
	if !paced(got, budget.TooManyWraps, 2*time.Minute) {
		t.Errorf("a thirty-first from the phone: Write = %+v, want %s for two minutes", got, budget.TooManyWraps)
	}
	if got := connection.Write(wrap(31), []string{alice}, tablet); got != (budget.Decision{}) {
		t.Errorf("one from the tablet: Write = %+v, want it to pass", got)
	}
	if got := connection.Write(wrap(32), []string{alice}, ""); got != (budget.Decision{}) {
		t.Errorf("one with no device: Write = %+v, want it to pass", got)
	}
	clock.Advance(got.Retry)
	if got := connection.Write(wrap(33), []string{alice}, phone); got != (budget.Decision{}) {
		t.Errorf("one from the phone after the wait: Write = %+v, want it to pass", got)
	}
}

// A wrap pays its login's bucket and its device's together, or neither: a wrap the device's budget refuses leaves the
// login's tokens, and one the login's refuses leaves the device's.
func TestWrapsPayLoginAndDeviceTogether(t *testing.T) {
	alice, bob := key(0), key(1)
	// Two a login at once, then one each 32 seconds; one a device an hour.
	b, _ := newBudget(t, budget.Limits{Wraps: budget.WriteLimit{Kinds: []nostr.Kind{1059},
		PerLogin: budget.Rate{Count: 2, Per: 64 * time.Second}, PerDevice: budget.Rate{Count: 1, Per: time.Hour}}})
	phone, tablet, laptop := device(t, "phone"), device(t, "tablet"), device(t, "laptop")
	connection := open(t, b, home)
	steps := []struct {
		name   string
		login  string
		device string
		want   time.Duration // the retry of a refusal; 0 for a pass
	}{
		{"alice on the phone", alice, phone, 0},
		{"alice on the phone again: the phone's spent", alice, phone, time.Hour},
		{"alice on the tablet: her second token is still hers", alice, tablet, 0},
		{"bob on the tablet: the tablet's spent", bob, tablet, time.Hour},
		{"alice on the laptop: she's spent", alice, laptop, 32 * time.Second},
		{"bob on the laptop: the laptop's token is still there", bob, laptop, 0},
	}
	for index, step := range steps {
		got := connection.Write(wrap(index), []string{step.login}, step.device)
		if step.want == 0 && got != (budget.Decision{}) || step.want != 0 && !paced(got, budget.TooManyWraps, step.want) {
			t.Errorf("%s: Write = %+v, want a retry of %v", step.name, got, step.want)
		}
	}
}

// A device sends at most Reports.PerDevice reports: events of the kinds Reports names, and events to the keys it
// names, whatever their kind, such as a report gift-wrapped to a relay's report key. Five a day refuses a sixth, in
// either form, for the 4.8 hours until one is back; a wrap to anyone else isn't a report; another device reports on
// its own; and a connection with no device pays nothing per device.
func TestReportsPerDevice(t *testing.T) {
	alice, reportKey, someone := key(0), key(900), key(901)
	report := nostr.Event{Kind: 1984, PubKey: alice, Tags: [][]string{{"p", someone, "spam"}}}
	wrappedTo := func(index int, recipient string) nostr.Event {
		event := wrap(index)
		event.Tags = [][]string{{"p", recipient}}
		return event
	}
	b, _ := newBudget(t, budget.Limits{
		Reports: budget.WriteLimit{Kinds: []nostr.Kind{1984}, Recipients: []string{reportKey},
			PerDevice: budget.Rate{Count: 5, Per: 24 * time.Hour}},
		Wraps: budget.WriteLimit{Kinds: []nostr.Kind{1059}, PerDevice: budget.Rate{Count: 100, Per: time.Hour}},
	})
	phone, tablet := device(t, "phone"), device(t, "tablet")
	connection := open(t, b, home)
	reports := []nostr.Event{report, report, report, wrappedTo(1, reportKey), wrappedTo(2, reportKey)}
	for index, event := range reports {
		if got := connection.Write(event, []string{alice}, phone); got != (budget.Decision{}) {
			t.Fatalf("report %d from the phone: Write = %+v, want it to pass", index+1, got)
		}
	}
	for _, event := range []nostr.Event{report, wrappedTo(3, reportKey)} {
		if got := connection.Write(event, []string{alice}, phone); !paced(got, budget.TooManyReports, 288*time.Minute) {
			t.Errorf("a sixth report, of kind %d, from the phone: Write = %+v, want %s for 4.8 hours", event.Kind, got,
				budget.TooManyReports)
		}
	}
	passes := []struct {
		name   string
		event  nostr.Event
		device string
	}{
		{"a wrap to someone else, from the phone", wrappedTo(4, someone), phone},
		{"a report from the tablet", report, tablet},
		{"a wrapped report from the tablet", wrappedTo(5, reportKey), tablet},
		{"a report with no device", report, ""},
	}
	for _, pass := range passes {
		if got := connection.Write(pass.event, []string{alice}, pass.device); got != (budget.Decision{}) {
			t.Errorf("%s: Write = %+v, want it to pass", pass.name, got)
		}
	}
}
