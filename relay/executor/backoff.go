package executor

import (
	"math"
	"time"
)

// Backoff is how long the executor waits before it runs a failed step again: waits that grow from Initial by
// Multiplier, up to Max, where they stay. The zero Backoff is DefaultBackoff.
type Backoff struct {
	// Initial is the wait after a step's first failure. It's above zero.
	Initial time.Duration
	// Max is the longest wait: the waits grow up to it and stay there. It's at least Initial.
	Max time.Duration
	// Multiplier is how much longer each wait is than the one before, from 1.
	Multiplier float64
}

// DefaultBackoff is the backoff the executor waits by when Options don't say: from a second, doubling, up to five
// minutes.
func DefaultBackoff() Backoff {
	return Backoff{Initial: time.Second, Max: 5 * time.Minute, Multiplier: 2}
}

// orDefault is b, or DefaultBackoff for the zero Backoff. It returns ErrOptions for a backoff the executor can't wait
// by: no first wait, a longest wait shorter than the first, or a multiplier below 1 or that isn't a finite number.
func (b Backoff) orDefault() (Backoff, error) {
	if b == (Backoff{}) {
		return DefaultBackoff(), nil
	}
	if b.Initial <= 0 || b.Max < b.Initial || !(b.Multiplier >= 1) || math.IsInf(b.Multiplier, 0) {
		return Backoff{}, ErrOptions
	}
	return b, nil
}

// wait is the wait after failures failures in a row, from 1. It works in nanoseconds as a float, which grows to
// infinity rather than overflowing, and gives the longest wait once the float reaches it, so it converts back only a
// wait shorter than one.
func (b Backoff) wait(failures int) time.Duration {
	backoff := float64(b.Initial) * math.Pow(b.Multiplier, float64(max(failures, 1)-1))
	if backoff >= float64(b.Max) {
		return b.Max
	}
	return time.Duration(backoff)
}
