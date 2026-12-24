package wrap_test

import (
	"errors"
	"runtime"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/seal/sealtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// evidenceBound is the most evidence a report brings, as a relay's report intake keeps it: 64 KiB (atoms-safety SR6).
const evidenceBound = 64 << 10

// bytesAllocated is how many bytes of memory f allocates, as the runtime counts them. Tests that call it don't run
// in parallel, so what it counts is f's.
func bytesAllocated(f func()) uint64 {
	var before, after runtime.MemStats
	runtime.ReadMemStats(&before)
	f()
	runtime.ReadMemStats(&after)
	return after.TotalAlloc - before.TotalAlloc
}

func TestUnwrapRefusesAWrapLargerThanItOpensBeforeOpeningIt(t *testing.T) {
	ctx := t.Context()
	reports := wrap.NewMailbox(sealtest.NewHolder("report key"), testkit.Random("report key"), fixedNow,
		wrap.Options{MaxOpened: evidenceBound})
	wrapped, err := newMailbox("reporter", testkit.Random("reporter")).Wrap(ctx, report(reports.PublicKey()),
		reports.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := reports.Unwrap(ctx, wrapped); err != nil {
		t.Fatalf("a report within the bound: %v", err)
	}

	grown := func(change func(*nostr.Event)) nostr.Event {
		changed := wrapped
		changed.Tags = append([][]string{}, wrapped.Tags...)
		change(&changed)
		return changed
	}
	large := strings.Repeat("A", 16*evidenceBound)
	tests := []struct {
		name string
		wrap nostr.Event
	}{
		{"a large content", grown(func(e *nostr.Event) { e.Content = large })},
		{"a large tag", grown(func(e *nostr.Event) { e.Tags = append(e.Tags, []string{"t", large}) })},
		{"many small tags", grown(func(e *nostr.Event) {
			for range evidenceBound / 4 {
				e.Tags = append(e.Tags, []string{"t", ""})
			}
		})},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			var err error
			allocated := bytesAllocated(func() { _, err = reports.Unwrap(ctx, test.wrap) })
			if !errors.Is(err, wrap.TooLarge) {
				t.Errorf("got %v, want %v", err, wrap.TooLarge)
			}
			if allocated >= evidenceBound {
				t.Errorf("refusing it allocated %d bytes, past the %d the mailbox opens", allocated, evidenceBound)
			}
		})
	}
}

func TestMaxOpenedBoundsAWrapsSize(t *testing.T) {
	ctx := t.Context()
	to := sealtest.NewHolder("report key")
	wrapped, err := newMailbox("reporter", testkit.Random("reporter")).Wrap(ctx, report(to.PublicKey()),
		to.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	length := len(wrapped.Content)
	tests := []struct {
		name  string
		bound int
		want  error
	}{
		{"the default, 1 MiB", 0, nil},
		{"twice its content", 2 * length, nil},
		{"half its content", length / 2, wrap.TooLarge},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			reports := wrap.NewMailbox(to, testkit.Random("report key"), fixedNow, wrap.Options{MaxOpened: test.bound})
			if _, err := reports.Unwrap(ctx, wrapped); !errors.Is(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}
