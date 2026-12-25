package main

import (
	"context"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// The waits of the worker's loops.
const (
	// draftsEvery is how long the worker waits between its passes over the spool of drafts.
	draftsEvery = 10 * time.Second
	// firstWait is how long a loop waits before it tries again after its first failure; each failure in a row doubles
	// it, up to lastWait.
	firstWait = time.Second
	// lastWait is the longest a loop waits before it tries again.
	lastWait = 5 * time.Minute
	// keepEvery is how long the worker waits between its rounds of upkeep of its stores (keep): an hour, so the case
	// journal signs its last lines within one.
	keepEvery = time.Hour
)

// run runs the worker until ctx ends, and then returns ctx's error: it resumes the plans a stop cut short, beside its
// other work, as a plan may wait long on a service that's down; it follows the reports wrapped to the report key; it
// follows the requests to vanish the relay takes, and carries each out (takeVanish); it takes the drafts the relay's
// services write, a pass each draftsEvery; it takes each report refused as rate-limited again once it's due; it scans
// its cases' clocks, and tells the staff, as it starts and then each scanEvery; it serves the staff channel, when it
// has one; and it keeps its stores as it starts, and then each keepEvery. A loop that fails tries again after a wait
// that grows while its failures follow one another, and logs a line that says which loop failed, never what it read.
func (o *opened) run(ctx context.Context, log func(line string)) error {
	var group sync.WaitGroup
	group.Go(func() {
		if err := o.executor.Resume(ctx); err != nil && ctx.Err() == nil {
			log("mod-worker: a plan a stop cut short didn't finish; staff see its case in the queue")
		}
	})
	group.Go(func() {
		o.retry(ctx, "following the reports", log, func() error {
			return o.reports.Run(ctx, func(wrap nostr.Event) error { return o.worker.takeWrap(ctx, wrap) })
		})
	})
	group.Go(func() {
		o.retry(ctx, "following the requests to vanish", log, func() error {
			return o.vanishes.Run(ctx, func(request nostr.Event) error { return o.takeVanish(ctx, request) })
		})
	})
	group.Go(func() {
		o.retry(ctx, "taking the drafts", log, func() error {
			for {
				if err := o.worker.takeDrafts(ctx); err != nil {
					return err
				}
				select {
				case <-ctx.Done():
					return ctx.Err()
				case <-o.worker.clock.After(draftsEvery):
				}
			}
		})
	})
	group.Go(func() {
		o.retry(ctx, "taking the reports refused for their rate again", log, func() error {
			return o.worker.later.retake(ctx, o.worker.clock, o.worker.takeWrap)
		})
	})
	group.Go(func() {
		o.retry(ctx, "telling the clocks' alerts", log, func() error {
			for {
				if err := o.clocks.scan(ctx); err != nil {
					return err
				}
				select {
				case <-ctx.Done():
					return ctx.Err()
				case <-o.worker.clock.After(scanEvery):
				}
			}
		})
	})
	if o.staff != nil {
		group.Go(func() { o.serveStaff(ctx, log) })
	}
	group.Go(func() {
		o.retry(ctx, "keeping the stores", log, func() error {
			for {
				if err := o.keep(); err != nil {
					return err
				}
				select {
				case <-ctx.Done():
					return ctx.Err()
				case <-o.worker.clock.After(keepEvery):
				}
			}
		})
	})
	group.Wait()
	return ctx.Err()
}

// retry runs work until ctx ends, running it again each time it fails, after a wait that doubles with each failure
// in a row from firstWait to lastWait, and starts again from firstWait once work ran for lastWait or more. It logs a
// line naming what failed, as loop names it, for each failure.
func (o *opened) retry(ctx context.Context, loop string, log func(line string), work func() error) {
	clock, failures := o.worker.clock, 0
	for {
		began := clock.Now()
		_ = work() // its error names what failed, which the loop's name says, so the line holds no more
		if ctx.Err() != nil {
			return
		}
		if clock.Now().Sub(began) >= lastWait {
			failures = 0
		}
		failures++
		wait := min(firstWait<<min(failures-1, 16), lastWait)
		log("mod-worker: " + loop + " failed; trying again in " + wait.String())
		select {
		case <-ctx.Done():
			return
		case <-clock.After(wait):
		}
	}
}
