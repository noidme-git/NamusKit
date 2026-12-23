package push

import (
	"slices"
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

// check checks the limits, at their JSON path: each bucket's name, scope and numbers; each class's name and the
// buckets it takes from; and that every bucket is taken from.
func (l ClassLimits) check(c *checker, at string) {
	var buckets []string
	for index, bucket := range l.Buckets {
		path := at + ".buckets" + item(index)
		c.name(path+".name", bucket.Name)
		if c.unique(path+".name", bucket.Name, buckets) {
			buckets = append(buckets, bucket.Name)
		}
		if bucket.Scope == "" {
			c.refuse(path+".scope", Missing)
		}
		if bucket.Burst < 1 {
			c.refuse(path+".burst", BadCount)
		}
		if bucket.Refill < 1 {
			c.refuse(path+".refill", BadCount)
		}
		if time.Duration(bucket.Per) <= 0 {
			c.refuse(path+".per", BadSpan)
		}
	}
	var classes []string
	for index, limit := range l.Classes {
		path := at + ".classes" + item(index)
		c.name(path+".class", limit.Class)
		if c.unique(path+".class", limit.Class, classes) {
			classes = append(classes, limit.Class)
		}
		if len(limit.Buckets) == 0 {
			c.refuse(path+".buckets", Missing)
		}
		for step, name := range limit.Buckets {
			switch {
			case !slices.Contains(buckets, name):
				c.refuse(path+".buckets"+item(step), UnknownBucket)
			case slices.Contains(limit.Buckets[:step], name):
				c.refuse(path+".buckets"+item(step), Repeated)
			}
		}
	}
	for index, bucket := range l.Buckets {
		if bucket.Name != "" && !slices.ContainsFunc(l.Classes, func(limit ClassLimit) bool {
			return slices.Contains(limit.Buckets, bucket.Name)
		}) {
			c.refuse(at+".buckets"+item(index), UnusedBucket)
		}
	}
}

// checkClasses refuses, with UnknownClass, a class the limits give that none of the templates has.
func (l ClassLimits) checkClasses(c *checker, at string, templates []Template) {
	for index, limit := range l.Classes {
		if limit.Class != "" && !slices.ContainsFunc(templates, func(t Template) bool { return t.Class == limit.Class }) {
			c.refuse(at+".classes"+item(index)+".class", UnknownClass)
		}
	}
}

// classLimit is the index of a class's ClassLimit, or -1 when the limits don't give it.
func (l ClassLimits) classLimit(class string) int {
	return slices.IndexFunc(l.Classes, func(limit ClassLimit) bool { return limit.Class == class })
}
