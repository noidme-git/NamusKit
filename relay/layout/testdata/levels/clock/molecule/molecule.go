// Package molecule reads and waits on the clock under another name.
//
// Level: molecule.
package molecule

import clock "time"

// Clock gives the real clock as a value.
func Clock() func() clock.Time { return clock.Now }

// Age reads the clock.
func Age(t clock.Time) clock.Duration { return clock.Since(t) }

// Wait waits on the clock.
func Wait() { clock.Sleep(clock.Second) }
