package follow_test

import (
	"errors"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/follow/followtest"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// ids gives the IDs of the test events of the numbers given.
func ids(numbers ...int) []string {
	var out []string
	for _, n := range numbers {
		out = append(out, event(n, 0, 0).ID)
	}
	return out
}

// reconcileReads gives the IDs and the limit of each stored read source was asked for after the first skip.
func reconcileReads(requests []followtest.Request, skip int) ([][]int, []int64) {
	var asked [][]int
	var limits []int64
	for _, request := range requests[skip:] {
		if request.Live {
			continue
		}
		asked = append(asked, numbers(request.Filter.IDs))
		limit := int64(-1)
		if request.Filter.Limit != nil {
			limit = *request.Filter.Limit
		}
		limits = append(limits, limit)
	}
	return asked, limits
}

func TestReconcileReportsTheIDsARelayNoLongerHolds(t *testing.T) {
	source := fake(event(1, note, at(-500)), event(2, note, at(-400)), event(3, note, at(-300)),
		event(4, note, at(-200)), event(5, note, at(-100)))
	r := run(t, source, kinds(note), follow.Options{IDsPerRead: 2})
	r.waitFor(t, follow.Live)
	r.expect(t, 5, 4, 3, 2, 1)
	// A delete on the relay's own machine: no read the follower holds hears of it.
	source.Remove(ids(2, 4)...)
	before := len(source.Requests())
	gone, err := r.follower.Reconcile(t.Context(), ids(1, 2, 3, 4, 5, 2, 9))
	if err != nil {
		t.Fatalf("Reconcile: %v", err)
	}
	if got := numbers(gone); !slices.Equal(got, []int{2, 4, 9}) {
		t.Errorf("Reconcile reported %v gone, want [2 4 9], in the order given, each once", got)
	}
	asked, limits := reconcileReads(source.Requests(), before)
	if want := [][]int{{1, 2}, {3, 4}, {5, 9}}; !slices.EqualFunc(asked, want, slices.Equal) {
		t.Errorf("Reconcile asked for %v, want %v", asked, want)
	}
	if want := []int64{2, 2, 2}; !slices.Equal(limits, want) {
		t.Errorf("Reconcile's reads had the limits %v, want %v", limits, want)
	}
	r.stop(t)
}

func TestReconcileReadsTheStoredSource(t *testing.T) {
	live, stored := fake(), fake(event(1, note, at(-100)))
	follower, err := follow.New(live, kinds(note), follow.Options{Stored: stored, Clock: newWatchedClock()})
	if err != nil {
		t.Fatal(err)
	}
	gone, err := follower.Reconcile(t.Context(), ids(1, 2))
	if err != nil || !slices.Equal(numbers(gone), []int{2}) {
		t.Errorf("Reconcile reported %v gone and %v, want [2]", numbers(gone), err)
	}
	if len(live.Requests()) != 0 {
		t.Errorf("Reconcile read the live source: %v", live.Requests())
	}
}

func TestReconcileReadsAScanThatPrintsItsEventsByID(t *testing.T) {
	// A relay looks events up by ID in its index of IDs, which may give them by ID rather than newest first: here 1,
	// then 3, the newer.
	scan, _ := scanSource(t, fakeScanScript{"out": printed(event(1, note, at(-300)), event(3, note, at(-100)))},
		[]string{"scan"}, follow.ScanOptions{})
	follower, err := follow.New(fake(), kinds(note), follow.Options{Stored: scan, Clock: newWatchedClock()})
	if err != nil {
		t.Fatal(err)
	}
	gone, err := follower.Reconcile(t.Context(), ids(1, 2, 3))
	if err != nil || !slices.Equal(numbers(gone), []int{2}) {
		t.Errorf("Reconcile reported %v gone and %v, want [2]", numbers(gone), err)
	}
}

func TestReconcileReturnsAReadsFailure(t *testing.T) {
	source := fake(event(1, note, at(-100)))
	follower, err := follow.New(source, kinds(note), follow.Options{Clock: newWatchedClock()})
	if err != nil {
		t.Fatal(err)
	}
	source.Fail(errDropped)
	if gone, err := follower.Reconcile(t.Context(), ids(1, 2)); !errors.Is(err, errDropped) || gone != nil {
		t.Errorf("Reconcile returned %v and %v, want no IDs and the read's error", numbers(gone), err)
	}
	if gone, err := follower.Reconcile(t.Context(), nil); err != nil || gone != nil {
		t.Errorf("Reconcile of no IDs returned %v and %v, want nothing", gone, err)
	}
	if len(source.Requests()) != 1 {
		t.Errorf("Reconcile of no IDs read the source: %v", source.Requests())
	}
}

func TestNewRefusesIDsPerReadBelowZero(t *testing.T) {
	if _, err := follow.New(fake(), nostr.Filter{}, follow.Options{IDsPerRead: -1}); !errors.Is(err, follow.ErrOptions) {
		t.Errorf("New returned %v, want ErrOptions", err)
	}
}
