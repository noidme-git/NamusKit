package push_test

import (
	"fmt"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/push"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// A push relay's numbers as data: a ring 5 a minute and 30 an hour on a pass, with 30 a minute, 12 a minute and 80 an
// hour on a device; a message 5 at once, then 1 a minute; media 20 an hour; a ring-back 1 each 10 minutes and 6 a
// day; safety 30 an hour; an SOS 6 an hour on its own bucket; and 90 alerts an hour on a device, which messages,
// media and ring-backs share, with 60 an hour for safety.
const sampleLimits = `{
 "buckets": [
  {"name": "pass.ring.minute", "scope": "pass", "burst": 5, "refill": 5, "per": "1m"},
  {"name": "pass.ring.hour", "scope": "pass", "burst": 30, "refill": 30, "per": "1h"},
  {"name": "device.ring.ceiling", "scope": "device", "burst": 30, "refill": 30, "per": "1m"},
  {"name": "device.ring.minute", "scope": "device", "burst": 12, "refill": 12, "per": "1m"},
  {"name": "device.ring.hour", "scope": "device", "burst": 80, "refill": 80, "per": "1h"},
  {"name": "pass.message", "scope": "pass", "burst": 5, "refill": 1, "per": "1m"},
  {"name": "pass.media", "scope": "pass", "burst": 20, "refill": 20, "per": "1h"},
  {"name": "pass.ringback.short", "scope": "pass", "burst": 1, "refill": 1, "per": "10m"},
  {"name": "pass.ringback.day", "scope": "pass", "burst": 6, "refill": 6, "per": "1d"},
  {"name": "pass.safety", "scope": "pass", "burst": 30, "refill": 30, "per": "1h"},
  {"name": "pass.sos", "scope": "pass", "burst": 6, "refill": 6, "per": "1h"},
  {"name": "device.alerts", "scope": "device", "burst": 90, "refill": 90, "per": "1h"},
  {"name": "device.safety", "scope": "device", "burst": 60, "refill": 60, "per": "1h"}
 ],
 "classes": [
  {"class": "ring", "buckets": ["pass.ring.minute", "pass.ring.hour", "device.ring.ceiling", "device.ring.minute",
   "device.ring.hour"]},
  {"class": "message", "buckets": ["pass.message", "device.alerts"]},
  {"class": "media", "buckets": ["pass.media", "device.alerts"]},
  {"class": "ringback", "buckets": ["pass.ringback.short", "pass.ringback.day", "device.alerts"]},
  {"class": "safety", "buckets": ["pass.safety", "device.safety"]},
  {"class": "sos", "buckets": ["pass.sos"]}
 ]
}`

// rateTable runs limits on ratelimit's token buckets, as a push relay does: each bucket is a limit whose class is the
// bucket's name, so classes that name one bucket share it.
func rateTable(t *testing.T, limits push.ClassLimits) *ratelimit.Table {
	t.Helper()
	var config ratelimit.Config
	for _, bucket := range limits.Buckets {
		config.Limits = append(config.Limits, ratelimit.Limit{Class: ratelimit.Class(bucket.Name),
			Scope: ratelimit.Scope(bucket.Scope), Burst: bucket.Burst, PerSecond: bucket.PerSecond()})
	}
	start := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	table, err := ratelimit.NewTable(config, func() time.Time { return start })
	if err != nil {
		t.Fatal(err)
	}
	return table
}

// keys names the bucket of each key a push of class takes a token from: the pass's or the device's, by its scope.
func keys(limits push.ClassLimits, class, pass, device string) []ratelimit.Key {
	var named []ratelimit.Key
	for _, bucket := range limits.TakenBy(class) {
		id := pass
		if bucket.Scope == push.ScopeDevice {
			id = device
		}
		named = append(named, ratelimit.Key{Class: ratelimit.Class(bucket.Name), Scope: ratelimit.Scope(bucket.Scope),
			ID: id})
	}
	return named
}

func TestClassLimitsRunOnRateTables(t *testing.T) {
	var limits push.ClassLimits
	if err := strict.Decode([]byte(sampleLimits), &limits); err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		class  string
		passes int
		wait   time.Duration
	}{
		{"ring", 5, 12 * time.Second},
		{"message", 5, time.Minute},
		{"media", 20, 3 * time.Minute},
		{"ringback", 1, 10 * time.Minute},
		{"safety", 30, 2 * time.Minute},
		{"sos", 6, 10 * time.Minute},
	}
	for _, test := range tests {
		t.Run(test.class, func(t *testing.T) {
			table := rateTable(t, limits)
			named := keys(limits, test.class, "a pass", "a device")
			if len(named) == 0 {
				t.Fatal("the class takes from no bucket")
			}
			for take := range test.passes {
				if _, ok := table.Take(1, named...); !ok {
					t.Fatalf("push %d refused", take+1)
				}
			}
			wait, ok := table.Take(1, named...)
			if ok || wait.Round(time.Millisecond) != test.wait {
				t.Errorf("the next push: ok %v, wait %v; want refused, wait %v", ok, wait, test.wait)
			}
		})
	}
}

func TestClassesShareABucketTheyBothName(t *testing.T) {
	var limits push.ClassLimits
	if err := strict.Decode([]byte(sampleLimits), &limits); err != nil {
		t.Fatal(err)
	}
	table := rateTable(t, limits)
	classes := []string{"message", "media", "ringback"}
	for take := range 90 {
		pass := fmt.Sprintf("pass %d", take)
		if _, ok := table.Take(1, keys(limits, classes[take%3], pass, "one device")...); !ok {
			t.Fatalf("alert %d refused", take+1)
		}
	}
	wait, ok := table.Take(1, keys(limits, "message", "another pass", "one device")...)
	if ok || wait.Round(time.Millisecond) != 40*time.Second {
		t.Errorf("the 91st alert to one device: ok %v, wait %v; want refused, wait 40s", ok, wait)
	}
	if _, ok := table.Take(1, keys(limits, "safety", "another pass", "one device")...); !ok {
		t.Error("a safety push was refused: safety has a bucket of its own on the device")
	}
}

func TestAClassNoBucketNamesTakesFromNone(t *testing.T) {
	var limits push.ClassLimits
	if err := strict.Decode([]byte(sampleLimits), &limits); err != nil {
		t.Fatal(err)
	}
	if got := limits.TakenBy("listing"); got != nil {
		t.Errorf("got %v, want none", got)
	}
}
