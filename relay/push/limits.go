package push

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
)

// ClassLimits are the limits that pace an app's pushes, class by class: the token buckets the push relay keeps, and
// for each class of push the buckets that one push of it takes a token from. A push goes only when every one of its
// buckets can pay, so the strictest decides. Classes that name one bucket share it: messages and media may draw on
// one allowance for a device.
//
// The relay runs them on ratelimit: each bucket is a ratelimit.Limit whose class is the bucket's name and whose
// scope is the bucket's, with the bucket's burst and PerSecond.
type ClassLimits struct {
	// Buckets lists the buckets, each under a name of its own.
	Buckets []Bucket `json:"buckets"`
	// Classes lists, for each class of push, the buckets it takes from.
	Classes []ClassLimit `json:"classes"`
}

// Bucket is one token bucket, kept for each key of its scope: Burst tokens at once, then Refill more each Per,
// never more than Burst. "20 an hour" is a burst of 20 and a refill of 20 each hour; "5 at once, then 1 a minute"
// is a burst of 5 and a refill of 1 each minute.
type Bucket struct {
	// Name names the bucket, as the classes that take from it name it.
	Name string `json:"name"`
	// Scope says what the bucket is kept for: each pass, or each device.
	Scope Scope `json:"scope"`
	// Burst is the most tokens the bucket holds: the pushes that may go at once.
	Burst int `json:"burst"`
	// Refill is the tokens the bucket gains each Per.
	Refill int `json:"refill"`
	// Per is the time over which the bucket gains Refill tokens.
	Per config.Duration `json:"per"`
}

// PerSecond is the tokens the bucket gains a second, Refill over Per: ratelimit.Limit's PerSecond.
func (b Bucket) PerSecond() float64 {
	return float64(b.Refill) / time.Duration(b.Per).Seconds()
}

// ClassLimit names the buckets one class of push takes a token from, one from each for every push of the class.
type ClassLimit struct {
	// Class is the class of push, as templates name it.
	Class string `json:"class"`
	// Buckets names the buckets a push of the class takes from, each once.
	Buckets []string `json:"buckets"`
}

// TakenBy is the buckets one push of a class takes a token from, in the order its ClassLimit names them, or nil for
// a class the limits don't give.
func (l ClassLimits) TakenBy(class string) []Bucket {
	var taken []Bucket
	for _, limit := range l.Classes {
		if limit.Class != class {
			continue
		}
		for _, name := range limit.Buckets {
			for _, bucket := range l.Buckets {
				if bucket.Name == name {
					taken = append(taken, bucket)
				}
			}
		}
	}
	return taken
}

// Scope says what a bucket is kept for, so one is kept for each: each pass, or each device a push goes to. They
// are ratelimit scopes of the push relay's own.
type Scope string

const (
	// ScopePass keeps a bucket for each pass: what one sender may push to one app on one device.
	ScopePass Scope = "pass"
	// ScopeDevice keeps a bucket for each device: what every sender together may push to it.
	ScopeDevice Scope = "device"
)

// UnmarshalText reads a Scope, and refuses any other text with BadScope.
func (s *Scope) UnmarshalText(text []byte) error {
	switch scope := Scope(text); scope {
	case ScopePass, ScopeDevice:
		*s = scope
		return nil
	}
	return BadScope
}
