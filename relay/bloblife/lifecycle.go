package bloblife

import (
	"fmt"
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

// Policy is a namespace's rules for its blobs.
type Policy struct {
	// ServePending lets the server serve a blob before a classifier has found it clean. It is false for public
	// images, so a reader gets nothing until the check is done, and true for sealed bytes, which no one checks.
	ServePending bool
	// DefaultClass names the clock class of a ticket about a blob a classifier flagged or blocked.
	DefaultClass string
	// MaxOwners is the most owners a blob has: an upload by one more uploader is refused. Zero keeps
	// DefaultMaxOwners.
	MaxOwners int
}

// DefaultMaxOwners is the most owners a blob has when its policy gives no bound.
const DefaultMaxOwners = 64

// Lifecycle decides what becomes of a namespace's blobs, by its policy. It doesn't change once made, so several
// goroutines may use it at once.
type Lifecycle struct {
	policy     Policy
	classifier contract.Classifier
	bans       func() *bans.List
	now        func() time.Time
}

// New makes a Lifecycle, or refuses options that break their rules with an error that wraps ErrOptions and says
// which: a Bans or Now not given; no Classifier where pending blobs aren't served, so no blob would ever be; or a
// MaxOwners below zero.
func New(options Options) (*Lifecycle, error) {
	policy := options.Policy
	switch {
	case options.Classifier == nil && !policy.ServePending:
		return nil, fmt.Errorf("%w: no Classifier, and pending blobs aren't served", ErrOptions)
	case options.Bans == nil:
		return nil, fmt.Errorf("%w: no Bans", ErrOptions)
	case options.Now == nil:
		return nil, fmt.Errorf("%w: no Now", ErrOptions)
	case policy.MaxOwners < 0:
		return nil, fmt.Errorf("%w: MaxOwners below zero", ErrOptions)
	case policy.MaxOwners == 0:
		policy.MaxOwners = DefaultMaxOwners
	}
	return &Lifecycle{policy: policy, classifier: options.Classifier, bans: options.Bans, now: options.Now}, nil
}
