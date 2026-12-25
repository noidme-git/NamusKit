package nip11

import (
	"encoding/json"
	"fmt"
	"math"
	"time"
)

// Limitation is what a relay accepts, as its document's limitation object publishes it. Each limit is left out while
// it's zero, and a client then falls back to its own.
type Limitation struct {
	// MaxMessageLength is the most bytes one message to the relay may hold (max_message_length).
	MaxMessageLength int
	// MaxSubscriptions is the most subscriptions one connection may hold open (max_subscriptions).
	MaxSubscriptions int
	// MaxLimit is the most stored events one filter is served, whatever limit it asks for (max_limit).
	MaxLimit int
	// DefaultLimit is the most stored events one filter is served when it asks for no limit (default_limit).
	DefaultLimit int
	// MaxFilters is the most filters one request may hold (max_filters, which an earlier NIP-11 named and relays
	// still publish).
	MaxFilters int
	// MaxFilterValues is the most values one filter may hold across all its lists: its IDs, its authors, its kinds
	// and every tag's values together (the extension max_filter_values).
	MaxFilterValues int
	// MaxEventTags is the most tags one event may have (max_event_tags).
	MaxEventTags int
	// MaxContentLength is the most characters an event's content may hold (max_content_length).
	MaxContentLength int
	// MinPowDifficulty is the fewest leading zero bits an event's ID must have, its proof of work (NIP-13)
	// (min_pow_difficulty).
	MinPowDifficulty int
	// AuthRequired says the relay asks a client to log in (NIP-42) before it accepts anything (auth_required).
	AuthRequired bool
	// RestrictedWrites says the relay accepts events only from some authors or of some kinds (restricted_writes).
	RestrictedWrites bool
	// CreatedAtLowerLimit is how long before the relay's present time an event may be dated, in whole seconds
	// (created_at_lower_limit).
	CreatedAtLowerLimit time.Duration
	// CreatedAtUpperLimit is how long after the relay's present time an event may be dated, in whole seconds
	// (created_at_upper_limit).
	CreatedAtUpperLimit time.Duration
	// WritesPerNetwork is how fast the devices behind one network address, which the relay counts as one sender,
	// may write together (the extension write_buckets.network).
	WritesPerNetwork WriteBucket
	// WritesPerKey is how fast one author's key may write, from any network (the extension write_buckets.key).
	WritesPerKey WriteBucket
}

// WriteBucket is how fast one sender may write: a token bucket that holds Burst writes and gains RefillPerSecond
// each second, never more than Burst. It's left out while both are zero.
type WriteBucket struct {
	// Burst is how many writes may go at once, when the bucket is full.
	Burst int `json:"burst"`
	// RefillPerSecond is how many writes the bucket gains each second.
	RefillPerSecond float64 `json:"refill_per_second"`
}

// Error is a refusal of this package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// The package's refusals. The error that wraps one names the value and what's wrong with it.
const (
	// ErrLimitation is a limitation with a value that can't be a limit.
	ErrLimitation Error = "nip11: limitation refused"
	// ErrDocument is a document with a value it can't hold.
	ErrDocument Error = "nip11: document refused"
)

// MarshalJSON writes the limitation as NIP-11's limitation object, its keys sorted, leaving out each limit that's
// zero. It refuses with ErrLimitation a number below zero, an age below zero or not in whole seconds, and a bucket
// with only one of its burst and refill, a burst below zero, or a refill below zero or not a finite number.
func (l Limitation) MarshalJSON() ([]byte, error) {
	fields := map[string]any{}
	numbers := []struct {
		key   string
		value int
	}{
		{"max_message_length", l.MaxMessageLength},
		{"max_subscriptions", l.MaxSubscriptions},
		{"max_limit", l.MaxLimit},
		{"default_limit", l.DefaultLimit},
		{"max_filters", l.MaxFilters},
		{"max_filter_values", l.MaxFilterValues},
		{"max_event_tags", l.MaxEventTags},
		{"max_content_length", l.MaxContentLength},
		{"min_pow_difficulty", l.MinPowDifficulty},
	}
	for _, number := range numbers {
		switch {
		case number.value < 0:
			return nil, fmt.Errorf("%w: %s: a number below zero", ErrLimitation, number.key)
		case number.value > 0:
			fields[number.key] = number.value
		}
	}
	flags := []struct {
		key   string
		value bool
	}{
		{"auth_required", l.AuthRequired},
		{"restricted_writes", l.RestrictedWrites},
	}
	for _, flag := range flags {
		if flag.value {
			fields[flag.key] = true
		}
	}
	ages := []struct {
		key   string
		value time.Duration
	}{
		{"created_at_lower_limit", l.CreatedAtLowerLimit},
		{"created_at_upper_limit", l.CreatedAtUpperLimit},
	}
	for _, age := range ages {
		switch {
		case age.value < 0:
			return nil, fmt.Errorf("%w: %s: an age below zero", ErrLimitation, age.key)
		case age.value%time.Second != 0:
			return nil, fmt.Errorf("%w: %s: not a whole number of seconds", ErrLimitation, age.key)
		case age.value > 0:
			fields[age.key] = int64(age.value / time.Second)
		}
	}
	buckets := map[string]WriteBucket{}
	named := []struct {
		key    string
		bucket WriteBucket
	}{
		{"network", l.WritesPerNetwork},
		{"key", l.WritesPerKey},
	}
	for _, each := range named {
		if problem := each.bucket.problem(); problem != "" {
			return nil, fmt.Errorf("%w: write_buckets.%s: %s", ErrLimitation, each.key, problem)
		}
		if each.bucket != (WriteBucket{}) {
			buckets[each.key] = each.bucket
		}
	}
	if len(buckets) > 0 {
		fields["write_buckets"] = buckets
	}
	return json.Marshal(fields)
}

// problem is what's wrong with the bucket, if it can't be one: a refill that isn't a finite number, a burst or a
// refill below zero, or only one of them set; "" for a bucket that can be one. A bucket with neither is left out,
// and isn't wrong.
func (b WriteBucket) problem() string {
	switch {
	case math.IsNaN(b.RefillPerSecond) || math.IsInf(b.RefillPerSecond, 0):
		return "a refill that isn't a finite number"
	case b.Burst < 0 || b.RefillPerSecond < 0:
		return "a burst or a refill below zero"
	case (b.Burst == 0) != (b.RefillPerSecond == 0):
		return "a burst with no refill, or a refill with no burst"
	}
	return ""
}
