// Package contracttest is test support for the services that use package contract's seams: a fake of each seam,
// which gives the answers a test scripts and records the calls it takes, each in its own list and, when the test
// gives them one, in a Calls that several fakes share, so a test checks the order of calls across seams, as a plan's
// steps run. Several goroutines may use a fake at once. Mailbox is no fake but wrap.Mailbox, which does no I/O, over
// the key a seed works out, so a service tested with it meets what a command's mailbox takes and refuses.
//
// A fake takes a call on an ended context, records it, and returns the context's error, as an implementation would
// fail. Fakes don't log. Only tests and other test support import this package, which the layout tests check.
//
// Level: organism.
// Test support.
package contracttest

import (
	"slices"
	"sync"
)

// Call is one call a fake took: the fake, by its name ("classifier", or a step's own name), and the method.
type Call struct {
	// Fake names the fake that took the call.
	Fake string
	// Method names the method called, as the seam declares it, such as "Check".
	Method string
}

// Calls records the calls the fakes of one test take, in the order they take them. Its zero value is empty and
// ready; several goroutines may use it at once.
type Calls struct {
	lock  sync.Mutex
	calls []Call
}

// List returns the calls recorded so far, in order.
func (c *Calls) List() []Call {
	c.lock.Lock()
	defer c.lock.Unlock()
	return slices.Clone(c.calls)
}

// record adds a call; a nil Calls records nothing.
func (c *Calls) record(fake, method string) {
	if c == nil {
		return
	}
	c.lock.Lock()
	defer c.lock.Unlock()
	c.calls = append(c.calls, Call{Fake: fake, Method: method})
}
