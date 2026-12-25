package testkit_test

import (
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
)

// sink holds what a measured function allocates, so the compiler can't keep it off the heap.
var sink []byte

// Measure counts what the function it runs allocates, and no more: a mebibyte made on the heap counts as one
// allocation of at least that many bytes, and a function that allocates nothing counts as none, within the few bytes
// the runtime's own work may take meanwhile.
func TestMeasureCountsWhatTheFunctionAllocates(t *testing.T) {
	const size, room = 1 << 20, 64 << 10
	allocating := testkit.Measure(func() { sink = make([]byte, size) })
	if allocating.Allocations < 1 || allocating.Bytes < size || allocating.Bytes > size+room {
		t.Errorf("a mebibyte counted as %d allocations of %d bytes", allocating.Allocations, allocating.Bytes)
	}
	sink = nil
	idle := testkit.Measure(func() {})
	if idle.Bytes > room {
		t.Errorf("nothing counted as %d allocations of %d bytes", idle.Allocations, idle.Bytes)
	}
}
