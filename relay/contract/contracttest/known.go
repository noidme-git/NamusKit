package contracttest

import (
	"slices"
	"sync"
	"time"
)

// KnownKeys is a fake contract.KnownKeys. It knows the keys a test tells it of with Know, and records each key it's
// asked about, as "known-keys". Its zero value knows no key.
type KnownKeys struct {
	// Calls, when it's set, records each call beside the test's other fakes'.
	Calls *Calls

	lock  sync.Mutex
	until map[string]time.Time // each key it knows, and when it stops knowing it; the zero time for never
	asked []string
}

// Know tells the fake of key, which it then knows until until, or for good when until is the zero time. Telling it
// of a key again replaces that time.
func (k *KnownKeys) Know(key string, until time.Time) {
	k.lock.Lock()
	defer k.lock.Unlock()
	if k.until == nil {
		k.until = map[string]time.Time{}
	}
	k.until[key] = until
}

// IsKnown records key, and reports whether the fake was told of key, and now is before the time it knows key until.
func (k *KnownKeys) IsKnown(key string, now time.Time) bool {
	k.Calls.record("known-keys", "IsKnown")
	k.lock.Lock()
	defer k.lock.Unlock()
	k.asked = append(k.asked, key)
	until, isKnown := k.until[key]
	return isKnown && (until.IsZero() || now.Before(until))
}

// Asked returns the keys IsKnown was asked about, in order.
func (k *KnownKeys) Asked() []string {
	k.lock.Lock()
	defer k.lock.Unlock()
	return slices.Clone(k.asked)
}
