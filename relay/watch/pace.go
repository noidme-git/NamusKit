package watch

import (
	"cmp"
	"crypto/sha256"
	"fmt"
	"slices"
	"time"
)

// Pace is where a watch's alerts stand, all a Throttle needs to carry on as it was when it's made again, as when its
// matcher starts again and its counts are gone: the time the watch counts the listings new to it from, and when its
// last alert was sent. A matcher keeps each watch's Pace beside it, where it outlasts the matcher.
type Pace struct {
	// Since is the time the watch counts from, such as when its search was put: a listing published at or before it
	// is new to no one. The zero Time counts every listing.
	Since time.Time
	// Last is when the watch's last alert was sent, which began its quiet period; the zero Time before the first.
	Last time.Time
}

// Search is what a watch finds and how often it alerts, as one value two watches compare by: a digest of its cells,
// topics, label namespace, labels and kinds, each list as a set, and of its quiet period. A watch put again with the
// same Search, as when its device renews it with another pass or end, finds what it found as often, so it carries on
// its Pace; one put again with another Search finds other listings, or alerts at another pace, and starts afresh.
type Search [sha256.Size]byte

// Search is w's Search, in which its pass and its end take no part.
func (w Watch) Search() Search {
	return sha256.Sum256(fmt.Appendf(nil, "%q %q %q %q %d %d", setOf(w.Cells), setOf(w.Topics), w.LabelNamespace,
		setOf(w.Labels), setOf(w.Kinds), w.QuietPeriod))
}

// setOf is values as a set: sorted, each once.
func setOf[T cmp.Ordered](values []T) []T {
	return slices.Compact(slices.Sorted(slices.Values(values)))
}
