package push

import "github.com/noidme-git/NamusKit/relay/strict"

// What a profile or a template set is refused with, beyond strict's and config's refusals. Each says what the value
// must be, never what it was.
const (
	// BadScope is a bucket's scope that isn't one this package keeps buckets for.
	BadScope strict.Problem = "not a scope: pass or device"
)
