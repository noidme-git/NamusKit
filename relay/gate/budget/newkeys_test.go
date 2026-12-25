package budget_test

import (
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/gate/budget"
)

// A network makes at most NewKeysPerNetwork new keys, from all its connections together: twenty a day refuses a
// twenty-first for the 72 minutes until one is back. Another network makes its own, and with no rate, a network makes
// any.
func TestNewKeysPerNetwork(t *testing.T) {
	b, clock := newBudget(t, budget.Limits{NewKeysPerNetwork: budget.Rate{Count: 20, Per: 24 * time.Hour}})
	first, second := open(t, b, home), open(t, b, sameHome)
	for index := range 20 {
		connection := []*budget.Connection{first, second}[index%2]
		if got := connection.NewKey(""); got != (budget.Decision{}) {
			t.Fatalf("new key %d from the network: NewKey = %+v, want it to pass", index+1, got)
		}
	}
	got := first.NewKey(device(t, "phone"))
	if !paced(got, budget.TooManyNewKeys, 72*time.Minute) {
		t.Errorf("a twenty-first from the network: NewKey = %+v, want %s for 72 minutes", got, budget.TooManyNewKeys)
	}
	if got := open(t, b, nextHome).NewKey(""); got != (budget.Decision{}) {
		t.Errorf("one from another network: NewKey = %+v, want it to pass", got)
	}
	clock.Advance(got.Retry)
	if got := second.NewKey(""); got != (budget.Decision{}) {
		t.Errorf("one after the wait: NewKey = %+v, want it to pass", got)
	}

	t.Run("no rate", func(t *testing.T) {
		b, _ := newBudget(t, budget.Limits{NewKeysPerDevice: budget.Rate{Count: 3, Per: thirtyDays}})
		connection := open(t, b, home)
		for index := range 100 {
			if got := connection.NewKey(""); got != (budget.Decision{}) {
				t.Fatalf("new key %d: NewKey = %+v, want it to pass", index+1, got)
			}
		}
	})
}

// A new key pays its network's bucket and its device's together, or neither: one the device's budget refuses leaves
// the network's tokens, and one the network's refuses leaves the device's.
func TestNewKeysPayNetworkAndDeviceTogether(t *testing.T) {
	b, _ := newBudget(t, budget.Limits{NewKeysPerNetwork: budget.Rate{Count: 2, Per: 24 * time.Hour},
		NewKeysPerDevice: budget.Rate{Count: 1, Per: thirtyDays}})
	phone, tablet, laptop := device(t, "phone"), device(t, "tablet"), device(t, "laptop")
	steps := []struct {
		name    string
		address string
		device  string
		want    time.Duration // the retry of a refusal; 0 for a pass
	}{
		{"the phone, at home", home, phone, 0},
		{"the phone again: the phone's spent", home, phone, thirtyDays},
		{"the tablet, at home: the network's second is still there", home, tablet, 0},
		{"the laptop, at home: the network's spent", home, laptop, 12 * time.Hour},
		{"the laptop, next door: its token is still there", nextHome, laptop, 0},
	}
	for _, step := range steps {
		got := open(t, b, step.address).NewKey(step.device)
		if step.want == 0 && got != (budget.Decision{}) ||
			step.want != 0 && !paced(got, budget.TooManyNewKeys, step.want) {
			t.Errorf("%s: NewKey = %+v, want a retry of %v", step.name, got, step.want)
		}
	}
}

// A site makes at most NewKeysPerSite new keys, from all its networks together, beside each network's
// NewKeysPerNetwork: so a client routed a /48 makes no more than its site's, however many of its 65,536 networks it
// uses. Two a day refuse a third from another network of the site for the 12 hours until one is back; another site
// makes its own.
func TestNewKeysPerSite(t *testing.T) {
	b, clock := newBudget(t, budget.Limits{NewKeysPerNetwork: budget.Rate{Count: 20, Per: 24 * time.Hour},
		NewKeysPerSite: budget.Rate{Count: 2, Per: 24 * time.Hour}})
	for _, address := range []string{home, nextHome} {
		if got := open(t, b, address).NewKey(""); got != (budget.Decision{}) {
			t.Fatalf("a new key from %s: NewKey = %+v, want it to pass", address, got)
		}
	}
	got := open(t, b, farHome).NewKey("")
	if !paced(got, budget.TooManyNewKeys, 12*time.Hour) {
		t.Errorf("a third from the site: NewKey = %+v, want %s for 12 hours", got, budget.TooManyNewKeys)
	}
	if got := open(t, b, nextSite).NewKey(""); got != (budget.Decision{}) {
		t.Errorf("one from another site: NewKey = %+v, want it to pass", got)
	}
	clock.Advance(got.Retry)
	if got := open(t, b, farHome).NewKey(""); got != (budget.Decision{}) {
		t.Errorf("one after the wait: NewKey = %+v, want it to pass", got)
	}
}
