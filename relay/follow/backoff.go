package follow

import (
	"encoding/binary"
	"io"
	"math"
	"time"
)

// Backoff is how long a follower waits before it reads its source again after a failure: waits that grow from
// Initial by Multiplier up to Max, each made partly random by Jitter, so followers that failed together don't all
// try again together. The zero Backoff is DefaultBackoff.
type Backoff struct {
	// Initial is the wait after the first failure, before jitter. It's above zero.
	Initial time.Duration
	// Max is the longest wait, before jitter: the waits grow up to it and stay there. It's at least Initial. A follower
	// that was live for as long starts its waits again from Initial when it next fails.
	Max time.Duration
	// Multiplier is how much longer each wait is than the one before, from 1.
	Multiplier float64
	// Jitter is how much of each wait is random, from 0 to 1: at 0 every wait is the backoff; at 1, anywhere from no
	// time up to the backoff; at 0.5, from half the backoff up to all of it.
	Jitter float64
}

// DefaultBackoff is the backoff a follower waits by when Options don't say: from a second, doubling, up to a minute,
// half of each wait random.
func DefaultBackoff() Backoff {
	return Backoff{Initial: time.Second, Max: time.Minute, Multiplier: 2, Jitter: 0.5}
}

// isValid reports whether a follower can wait by the backoff.
func (b Backoff) isValid() bool {
	return b.Initial > 0 && b.Max >= b.Initial && b.Multiplier >= 1 && !math.IsInf(b.Multiplier, 0) &&
		b.Jitter >= 0 && b.Jitter <= 1
}

// wait is the wait after failures failures in a row, from 1, taking away up to Jitter of it by unit, a random number
// from 0 up to 1. It works in nanoseconds as a float, which grows to infinity rather than overflowing.
func (b Backoff) wait(failures int, unit float64) time.Duration {
	backoff := float64(b.Initial) * math.Pow(b.Multiplier, float64(max(failures, 1)-1))
	backoff = min(backoff, float64(b.Max))
	return time.Duration(backoff * (1 - b.Jitter*unit))
}

// randomUnit reads a random number from 0 up to 1 from random: 53 random bits, as many as a float holds exactly. A
// read that fails gives 0, so the wait is the whole backoff.
func randomUnit(random io.Reader) float64 {
	var bits [8]byte
	if _, err := io.ReadFull(random, bits[:]); err != nil {
		return 0
	}
	return float64(binary.BigEndian.Uint64(bits[:])>>11) / (1 << 53)
}
