package main

import (
	"slices"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/counts"
)

// clock is the plugin's time, which its rules, its facts, its ban list and its counts read.
type clock interface {
	counts.Clock
	// see shows the clock a request's time, which a clock that follows the requests moves on to.
	see(t time.Time)
	// ready returns once the counts wait on the clock, so their first hour starts at the clock's start.
	ready()
	// stop says the counts wait on the clock no more.
	stop()
}

// systemClock is the computer's own clock, which takes no notice of the requests' times.
type systemClock struct{}

func (systemClock) Now() time.Time                         { return time.Now() }
func (systemClock) After(d time.Duration) <-chan time.Time { return time.After(d) }
func (systemClock) see(time.Time)                          {}
func (systemClock) ready()                                 {}
func (systemClock) stop()                                  {}

// requestClock is the clock --test-clock gives. It shows its start until a request's time is later, then that time,
// and never goes back, so a test says when each decision is made by the requests it sends. As it moves on, it fires
// each wait that falls due, the earliest first, and after each it waits for whoever waited to wait again, as the
// counts do once they've written their line. So a line is written before the request that moves the clock to or past
// its hour is decided, it covers the time to that request's, however many hours the move skips, and the request
// counts in the next line.
type requestClock struct {
	lock    sync.Mutex
	waiting sync.Cond // signalled as a wait begins, and as the counts stop
	now     time.Time
	waits   []clockWait
	begun   int // the waits begun so far
	stopped bool
}

// clockWait is a wait on a requestClock: until its time, then its channel gets it.
type clockWait struct {
	at   time.Time
	fire chan time.Time
}

// newRequestClock makes a clock that shows start until a request's time is later.
func newRequestClock(start time.Time) *requestClock {
	c := &requestClock{now: start}
	c.waiting.L = &c.lock
	return c
}

// Now is the time the clock shows.
func (c *requestClock) Now() time.Time {
	c.lock.Lock()
	defer c.lock.Unlock()
	return c.now
}

// After returns a channel that gets the clock's time once a request moves it to d after now, or past it. A wait due
// already, as one begun while a request moves the clock on, fires within that move.
func (c *requestClock) After(d time.Duration) <-chan time.Time {
	c.lock.Lock()
	defer c.lock.Unlock()
	fire := make(chan time.Time, 1)
	c.waits = append(c.waits, clockWait{at: c.now.Add(d), fire: fire})
	c.begun++
	c.waiting.Broadcast()
	return fire
}

// see moves the clock on to t when t is later than it shows, and fires each wait that falls due, the earliest first,
// waiting after each for whoever waited to wait again, or for the counts to stop.
func (c *requestClock) see(t time.Time) {
	c.lock.Lock()
	defer c.lock.Unlock()
	if t.After(c.now) {
		c.now = t
	}
	for !c.stopped {
		begun := c.begun
		if !c.fireDue() {
			return
		}
		for c.begun == begun && !c.stopped {
			c.waiting.Wait()
		}
	}
}

// fireDue fires the earliest wait due at the time the clock shows, if there is one, and reports whether it did. The
// caller holds the lock.
func (c *requestClock) fireDue() bool {
	due := -1
	for index, w := range c.waits {
		if !w.at.After(c.now) && (due < 0 || w.at.Before(c.waits[due].at)) {
			due = index
		}
	}
	if due < 0 {
		return false
	}
	c.waits[due].fire <- c.now
	c.waits = slices.Delete(c.waits, due, due+1)
	return true
}

// ready returns once a wait has begun on the clock, or the counts stopped.
func (c *requestClock) ready() {
	c.lock.Lock()
	defer c.lock.Unlock()
	for c.begun == 0 && !c.stopped {
		c.waiting.Wait()
	}
}

// stop says the counts wait on the clock no more, so a move waits for them no longer.
func (c *requestClock) stop() {
	c.lock.Lock()
	defer c.lock.Unlock()
	c.stopped = true
	c.waiting.Broadcast()
}
