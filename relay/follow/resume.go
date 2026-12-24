package follow

import (
	"cmp"
	"crypto/sha256"
	"encoding/hex"
	"iter"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// DefaultMargin is how far before its resume point a follower that starts again reads, when Options don't say: two
// days, as NIP-59 backdates a gift wrap's created_at by up to two days.
const DefaultMargin = 48 * time.Hour

// checkpointEvery is the least time between two saves of the resume point while a follower is live.
const checkpointEvery = time.Minute

// ResumePoint is where a follower that starts again reads from: one record of its journal.
type ResumePoint struct {
	// Filter names the filter the point is for: the SHA-256 of its conditions, in hex. A follower ignores a point
	// saved for another filter, whose events it never read.
	Filter string `json:"filter"`
	// CreatedAt is the latest created_at of the events the follower handed on, in seconds since 1970 began, never
	// later than the follower's clock showed when the event arrived, or, for a stored one, when the backfill began.
	CreatedAt int64 `json:"created_at"`
}

// fingerprint names a filter's conditions: the SHA-256, in hex, of its JSON as NIP-01 gives it, with each list
// sorted, its repeats dropped, so the order a filter lists its values in doesn't change it. It returns MarshalJSON's
// refusal of a filter NIP-01 can't carry.
func fingerprint(f nostr.Filter) (string, error) {
	sorted := func(values []string) []string {
		if values == nil {
			return nil
		}
		return slices.Compact(slices.Sorted(slices.Values(values)))
	}
	f.IDs, f.Authors = sorted(f.IDs), sorted(f.Authors)
	if f.Kinds != nil {
		f.Kinds = slices.Compact(slices.SortedFunc(slices.Values(f.Kinds), cmp.Compare))
	}
	if f.Tags != nil {
		tags := map[string][]string{}
		for name, values := range f.Tags {
			tags[name] = sorted(values)
		}
		f.Tags = tags
	}
	text, err := f.MarshalJSON()
	if err != nil {
		return "", err
	}
	sum := sha256.Sum256(text)
	return hex.EncodeToString(sum[:]), nil
}

// loadPoint reads the last resume point the follower's journal holds, keeping it when it's for the follower's
// filter.
func (f *Follower) loadPoint() error {
	var last *ResumePoint
	err := f.resume.Replay(func(p ResumePoint) error {
		last = &p
		return nil
	})
	switch {
	case err != nil:
		return err
	case last == nil:
	case last.Filter != f.name:
		f.logf("follow: the resume point is for another filter, so the backfill reads from the filter's since")
	default:
		f.point, f.hasPoint = last.CreatedAt, true
	}
	return nil
}

// floor is the earliest created_at a backfill reads: the filter's since, or the resume point less the margin when
// that's later.
func (f *Follower) floor() *int64 {
	if !f.hasPoint {
		return f.filter.Since
	}
	from := max(f.point-int64(f.margin/time.Second), 0)
	if f.filter.Since != nil {
		from = max(from, *f.filter.Since)
	}
	return &from
}

// advance moves the resume point on to createdAt, an event's or a backfill's, held to the clock's time by, when the
// event arrived or the backfill began.
func (f *Follower) advance(createdAt int64, by time.Time) {
	createdAt = min(createdAt, by.Unix())
	if !f.hasPoint || createdAt > f.point {
		f.point, f.hasPoint, f.moved = createdAt, true, true
	}
}

// save writes the resume point to the journal when it has moved since the last save, as the journal's one record,
// and notes now as when it last tried. A failed save is logged, and the journal keeps the point before, which a start
// reads from, so it reads again more; the point stays moved, so the next save tries again.
func (f *Follower) save(now time.Time) {
	if f.resume == nil || !f.moved {
		return
	}
	f.triedAt = now
	point := ResumePoint{Filter: f.name, CreatedAt: f.point}
	if err := f.resume.Compact(iter.Seq[ResumePoint](func(yield func(ResumePoint) bool) { yield(point) })); err != nil {
		f.logf("follow: the resume point wasn't saved: %v", err)
		return
	}
	f.moved = false
}

// checkpoint saves the resume point while live, trying at most once a minute on the clock, so a save that fails is
// tried again a minute on, not at each event.
func (f *Follower) checkpoint(now time.Time) {
	if now.Sub(f.triedAt) >= checkpointEvery {
		f.save(now)
	}
}
