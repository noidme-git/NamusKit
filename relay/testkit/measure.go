package testkit

import "runtime"

// Cost is what the runtime counted while a function ran: the allocations made, and their bytes.
type Cost struct {
	// Allocations is how many heap allocations were made.
	Allocations uint64
	// Bytes is how many bytes they took.
	Bytes uint64
}

// Measure runs run and gives what the runtime counted while it ran: every allocation, whichever goroutine made it, so
// a test measures with nothing of its own running beside, as a test that doesn't call t.Parallel does. Work that
// allocates nothing goes uncounted, so a test bounds a reader's cost by these counts, never by a time, which a busy
// machine can't keep to.
func Measure(run func()) Cost {
	var before, after runtime.MemStats
	runtime.ReadMemStats(&before)
	run()
	runtime.ReadMemStats(&after)
	return Cost{Allocations: after.Mallocs - before.Mallocs, Bytes: after.TotalAlloc - before.TotalAlloc}
}
