package bloblife

import (
	"fmt"
	"maps"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/contract"
)

// Options are what a Lifecycle is made with: its namespace's policy, and what it reads.
type Options struct {
	// Policy is the namespace's rules for its blobs.
	Policy Policy
	// Classifier checks each new blob before the server serves it; nil for a namespace that checks none, such as one
	// for sealed bytes, which no classifier can read.
	Classifier contract.Classifier
	// Bans gives the relay's ban list as it is now, as a banfile.Reader's List does. It is required.
	Bans func() *bans.List
	// Now gives the time. It is required.
	Now func() time.Time
}

// Policy is a namespace's rules for its blobs. Its zero value serves no pending blob, waits the default times between
// checks, keeps DefaultMaxOwners owners a blob, deletes no blob by a clock, and takes no reports.
type Policy struct {
	// ServePending lets the server serve a blob before a classifier has found it clean. It is false for public
	// images, so a reader gets nothing until the check is done, and true for sealed bytes, which no one checks.
	ServePending bool
	// Classes names the clock class of a ticket about a blob by its label, as the instance's moderation clocks name
	// them, such as "intimate-images" for "nudity": the label a flagged or blocked blob's record keeps (Record.Label),
	// or the type a report gives a reported one, one of NIP-56's. Each label and class is a reason id, as the ban
	// list's why is (bans.IsReasonID).
	Classes map[string]string
	// DefaultClass names the clock class of a ticket whose label Classes doesn't name, as Classes names one. A namespace
	// with a classifier, or that takes reports, gives one.
	DefaultClass string
	// Reports lets the server take reports of its blobs (BUD-09), each of which drafts a ticket about every blob it
	// names that the server holds. It is true for public images, which anyone may see and report.
	Reports bool
	// RetryFirst is the wait after a check that reached no verdict, before the blob is due again; each try after
	// doubles it, up to RetryLongest. Zero waits DefaultRetryFirst.
	RetryFirst time.Duration
	// RetryLongest is the longest wait between tries, no shorter than RetryFirst. Zero waits DefaultRetryLongest.
	RetryLongest time.Duration
	// OrphanAfter deletes a blob no live event has ever named this long after its last upload, as a photo uploaded
	// for a listing never published: each upload of a blob never named, by a new owner or one again, gives its
	// uploader this long to publish an event that names it. It stops once a live event has named the blob, so an
	// upload of one named before never brings its deletion sooner. Zero for never.
	OrphanAfter time.Duration
	// UnusedAfter deletes a blob live events have named, but none for this long since one last did, or since its
	// last upload, when that came later, as a photo of a listing deleted; zero for never. It runs only once a live
	// event has named the blob, so where OrphanAfter is zero, a blob never named stays, and where UnusedAfter is
	// zero, a blob once named does.
	UnusedAfter time.Duration
	// Lifetime deletes a blob this long after its first upload, the time its Descriptor gives, however it's named or
	// uploaded again, as sealed bytes in transit; zero for never.
	Lifetime time.Duration
	// MaxOwners is the most owners a blob has, up to MostOwners: an upload by one more uploader is refused. Zero keeps
	// DefaultMaxOwners.
	MaxOwners int
}

// The waits between checks that reach no verdict, when a policy gives none.
const (
	// DefaultRetryFirst is the wait after the first.
	DefaultRetryFirst = 30 * time.Second
	// DefaultRetryLongest is the longest.
	DefaultRetryLongest = 15 * time.Minute
)

// DefaultMaxOwners is the most owners a blob has when its policy gives no bound.
const DefaultMaxOwners = 64

// MostOwners is the most owners a policy may give a blob: as many as one ticket draft names (contract.MaxDraftBytes).
const MostOwners = 128

// Lifecycle decides what becomes of a namespace's blobs, by its policy. It doesn't change once made, so several
// goroutines may use it at once.
type Lifecycle struct {
	policy     Policy
	classifier contract.Classifier
	bans       func() *bans.List
	now        func() time.Time
}

// New makes a Lifecycle, or refuses options that break their rules with an error that wraps ErrOptions and says
// which: a Bans or Now not given; no Classifier where pending blobs aren't served, so no blob would ever be; a
// Classifier, or Reports, with no DefaultClass; a label or class that isn't a reason id; a wait below zero, or a first
// wait longer than the longest; a retention clock below zero; or a MaxOwners below zero or above MostOwners.
func New(options Options) (*Lifecycle, error) {
	switch {
	case options.Bans == nil:
		return nil, fmt.Errorf("%w: no Bans", ErrOptions)
	case options.Now == nil:
		return nil, fmt.Errorf("%w: no Now", ErrOptions)
	case options.Classifier == nil && !options.Policy.ServePending:
		return nil, fmt.Errorf("%w: no Classifier, and pending blobs aren't served", ErrOptions)
	}
	policy, err := options.Policy.resolve(options.Classifier != nil || options.Policy.Reports)
	if err != nil {
		return nil, err
	}
	return &Lifecycle{policy: policy, classifier: options.Classifier, bans: options.Bans, now: options.Now}, nil
}

// resolve checks the policy, for a namespace that drafts tickets when drafts, and returns a copy with each zero value
// it gives a default for replaced by the default, and Classes copied, so a change to the caller's map changes nothing.
func (p Policy) resolve(drafts bool) (Policy, error) {
	if (drafts || p.DefaultClass != "") && !bans.IsReasonID(p.DefaultClass) {
		return Policy{}, fmt.Errorf("%w: a DefaultClass that isn't a reason id, or none where tickets are drafted",
			ErrOptions)
	}
	for label, class := range p.Classes {
		if !bans.IsReasonID(label) || !bans.IsReasonID(class) {
			return Policy{}, fmt.Errorf("%w: a label or a class that isn't a reason id", ErrOptions)
		}
	}
	p.Classes = maps.Clone(p.Classes)
	switch {
	case p.RetryFirst < 0 || p.RetryLongest < 0:
		return Policy{}, fmt.Errorf("%w: a wait below zero", ErrOptions)
	case p.OrphanAfter < 0 || p.UnusedAfter < 0 || p.Lifetime < 0:
		return Policy{}, fmt.Errorf("%w: a retention clock below zero", ErrOptions)
	case p.MaxOwners < 0 || p.MaxOwners > MostOwners:
		return Policy{}, fmt.Errorf("%w: a MaxOwners below zero or above %d", ErrOptions, MostOwners)
	}
	p.RetryFirst = or(p.RetryFirst, DefaultRetryFirst)
	p.RetryLongest = or(p.RetryLongest, DefaultRetryLongest)
	p.MaxOwners = or(p.MaxOwners, DefaultMaxOwners)
	if p.RetryFirst > p.RetryLongest {
		return Policy{}, fmt.Errorf("%w: a first wait longer than the longest", ErrOptions)
	}
	return p, nil
}

// or is value, or fallback when value is zero.
func or[T comparable](value, fallback T) T {
	var zero T
	if value == zero {
		return fallback
	}
	return value
}
