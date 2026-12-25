package main

import (
	"context"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/follow"
)

// checksAtOnce is the most classifier calls a namespace has going at once.
const checksAtOnce = 8

// failureWait is how long a check waits after the index or the spool failed to keep what it found, before it tries
// again.
const failureWait = time.Minute

// safety runs a namespace's safety checks (bloblife's Check and Apply): one at a time for each pending blob, from
// its upload, or from the server's start for a blob pending then, until a verdict moves it on. A check that reached
// no verdict waits on the clock for the blob's next try. A namespace with no classifier checks nothing.
//
// Bound: one check going for each blob the index holds pending, which the namespace's quota caps; each leaves
// once a verdict moves its blob on, or the server stops, as TestServesAPublicImageOnlyOnceClean shows, its wait
// ending once none is left.
type safety struct {
	site       *site
	classifies bool
	clock      follow.Clock
	slots      chan struct{} // a token for each classifier call going

	lock     sync.Mutex
	idle     *sync.Cond      // signalled, on lock, when the last check running ends
	ctx      context.Context // the server's, once start has run; nil before
	checking map[string]bool // the blobs a check runs for, by hash
}

// newSafety makes the safety checks of s, a namespace that classifies its blobs or doesn't.
func newSafety(s *site, classifies bool, clock follow.Clock) *safety {
	c := &safety{site: s, classifies: classifies, clock: clock, slots: make(chan struct{}, checksAtOnce),
		checking: map[string]bool{}}
	c.idle = sync.NewCond(&c.lock)
	return c
}

// start runs a check for each blob pending in the index, and for each upload from now on, until ctx ends.
func (c *safety) start(ctx context.Context) {
	if !c.classifies {
		return
	}
	c.lock.Lock()
	c.ctx = ctx
	c.lock.Unlock()
	for record := range c.site.index.Records() {
		if record.Safety == contract.SafetyPending {
			c.watch(record.Blob.Hash)
		}
	}
}

// watch runs a check for the blob hash names, unless one runs for it already. Before start, it leaves the blob to
// start's own look at the index, and once start's context ends, to the next start's.
func (c *safety) watch(hash string) {
	c.lock.Lock()
	defer c.lock.Unlock()
	if !c.classifies || c.ctx == nil || c.ctx.Err() != nil || c.checking[hash] {
		return
	}
	c.checking[hash] = true
	go c.check(c.ctx, hash)
}

// wait waits until no check runs, as each ends once its blob is decided or start's context ends.
func (c *safety) wait() {
	c.lock.Lock()
	defer c.lock.Unlock()
	for len(c.checking) > 0 {
		c.idle.Wait()
	}
}

// check asks about the blob hash names until a verdict moves it on: it waits for the blob's next try when a check
// reached no verdict, holds nothing while the classifier answers, and applies what it found to the record read again
// with the blob held, handing the moderators a flag's or a block's ticket draft in the same decision, so a draft is
// never lost to a crash once the record says what it found.
func (c *safety) check(ctx context.Context, hash string) {
	defer c.done(hash)
	s := c.site
	for {
		record := s.index.Record(hash)
		if record.Blob.Hash == "" || record.Safety != contract.SafetyPending {
			return
		}
		if !s.life.Due(record) {
			wait := record.NextCheck.Sub(c.clock.Now())
			if wait <= 0 || !c.sleep(ctx, wait) {
				return
			}
			continue
		}
		finding, asked := c.ask(ctx, record)
		if !asked {
			return
		}
		if finding.Err() != nil {
			s.counts.Add("checks.failed", 1)
		}
		kept, effects, err := s.index.Update(hash, func(fresh bloblife.Record) (bloblife.Record, bloblife.Effects,
			error) {
			next, effects := s.life.Apply(fresh, finding)
			if effects.Draft != nil {
				if _, err := s.drafts.Put(*effects.Draft); err != nil {
					return fresh, bloblife.Effects{}, err
				}
			}
			return next, effects, nil
		})
		if err != nil {
			s.counts.Add("failures", 1)
			if !c.sleep(ctx, failureWait) {
				return
			}
			continue
		}
		s.counts.Add(verdictName(kept.Safety), 1)
		if effects.Purge {
			s.purge(ctx)
		}
	}
}

// ask asks the classifier about record's blob, within the namespace's calls at once; false when ctx ends first.
func (c *safety) ask(ctx context.Context, record bloblife.Record) (bloblife.Finding, bool) {
	select {
	case c.slots <- struct{}{}:
	case <-ctx.Done():
		return bloblife.Finding{}, false
	}
	defer func() { <-c.slots }()
	finding := c.site.life.Check(ctx, record)
	return finding, ctx.Err() == nil
}

// sleep waits d on the clock; false when ctx ends first.
func (c *safety) sleep(ctx context.Context, d time.Duration) bool {
	select {
	case <-ctx.Done():
		return false
	case <-c.clock.After(d):
		return true
	}
}

// done ends the check of the blob hash names.
func (c *safety) done(hash string) {
	c.lock.Lock()
	defer c.lock.Unlock()
	delete(c.checking, hash)
	if len(c.checking) == 0 {
		c.idle.Broadcast()
	}
}

// verdictName is the counter of a check that left a blob in state.
func verdictName(state contract.SafetyState) string {
	switch state {
	case contract.SafetyClean:
		return "checks.clean"
	case contract.SafetyFlagged:
		return "checks.flagged"
	case contract.SafetyBlocked:
		return "checks.blocked"
	}
	return "checks.undecided"
}
