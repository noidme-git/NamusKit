// Package testkit is test support for the relay's packages: a clock a test moves by hand, a reader of random bytes
// that are the same on every run, folders of files that go when the test ends, the conformance files this module and
// the Swift kits trade, written and read, what a log must never hold of a test's session (Never), and what the fuzz
// tests share: the check that a fuzz test's seed corpus holds a unit table's refusals, the check that a refusal keeps
// strict's bounds, the keys a test plants that no refusal may repeat, the check that a program's loader keeps what
// every loader promises, a document as encoding/json's tokens show it, which a fuzz test checks what a strict reader
// took against, and what a function allocates, which a test bounds a reader's cost by. Only tests and other test
// support import it, which the layout tests check.
//
// Level: organism.
// Test support.
package testkit

import (
	"io"
	"io/fs"
	"math/rand/v2"
	"os"
	"path/filepath"
	"slices"
	"sync"
	"testing"
	"time"
)

// ManualClock is a clock a test moves by hand. It shows one time until Advance moves it on, and its timers fire
// only as Advance passes their times. Several goroutines may use it at once. Its Now fits where code takes the time
// as a func() time.Time.
type ManualClock struct {
	lock   sync.Mutex
	now    time.Time
	timers []manualTimer // waiting, in the order they were made
}

// manualTimer is a timer waiting for its time.
type manualTimer struct {
	due  time.Time
	fire chan time.Time
}

// NewManualClock makes a clock that shows start until it's moved.
func NewManualClock(start time.Time) *ManualClock {
	return &ManualClock{now: start}
}

// Now is the clock's time.
func (c *ManualClock) Now() time.Time {
	c.lock.Lock()
	defer c.lock.Unlock()
	return c.now
}

// After returns a channel that receives the clock's time once Advance brings the clock to d after now, as
// time.After does on the real clock. When d isn't above zero, the channel holds the time already.
func (c *ManualClock) After(d time.Duration) <-chan time.Time {
	c.lock.Lock()
	defer c.lock.Unlock()
	fire := make(chan time.Time, 1)
	if d <= 0 {
		fire <- c.now
		return fire
	}
	c.timers = append(c.timers, manualTimer{due: c.now.Add(d), fire: fire})
	return fire
}

// Advance moves the clock on by d. On the way it stops at each waiting timer's time, the earliest first and, of
// timers due at one time, the first made first, and fires the timer with that time; then it ends at d after the
// time it started from. It panics when d is below zero: the clock never goes back.
func (c *ManualClock) Advance(d time.Duration) {
	if d < 0 {
		panic("testkit: a ManualClock never goes back")
	}
	c.lock.Lock()
	defer c.lock.Unlock()
	end := c.now.Add(d)
	for {
		next := -1
		for index, timer := range c.timers {
			if !timer.due.After(end) && (next < 0 || timer.due.Before(c.timers[next].due)) {
				next = index
			}
		}
		if next < 0 {
			break
		}
		timer := c.timers[next]
		c.timers = slices.Delete(c.timers, next, next+1)
		c.now = timer.due
		timer.fire <- timer.due
	}
	c.now = end
}

// Random returns a reader of random bytes that are the same on every run for the same seed: math/rand/v2's ChaCha8,
// keyed with the seed's bytes padded with zeros to 32, so seeds that differ only in zeros at their end give the same
// bytes. It panics on a seed longer than 32 bytes. Give it where the code under test takes an io.Reader for its
// randomness, to one goroutine.
func Random(seed string) io.Reader {
	var key [32]byte
	if len(seed) > len(key) {
		panic("testkit: a seed is at most 32 bytes")
	}
	copy(key[:], seed)
	return rand.NewChaCha8(key)
}

// TempDir makes a folder that goes when the test ends, and writes files into it: each by its path in the folder,
// with slashes, and its contents, making the folders on the way. It fails the test on a path that would leave the
// folder, and returns the folder's path.
func TempDir(t testing.TB, files map[string]string) string {
	t.Helper()
	root := t.TempDir()
	for name, contents := range files {
		if !fs.ValidPath(name) || name == "." {
			t.Fatalf("testkit: %q isn't a path inside the folder", name)
			return ""
		}
		file := filepath.Join(root, filepath.FromSlash(name))
		if err := os.MkdirAll(filepath.Dir(file), 0o700); err != nil {
			t.Fatal(err)
			return ""
		}
		if err := os.WriteFile(file, []byte(contents), 0o600); err != nil {
			t.Fatal(err)
			return ""
		}
	}
	return root
}
