package wrap_test

import (
	"errors"
	"runtime"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/contract"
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
			if !errors.Is(err, contract.TooLarge) {
				t.Errorf("got %v, want %v", err, contract.TooLarge)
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
		{"half its content", length / 2, contract.TooLarge},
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

func TestMaxSealedBoundsWhatWrapAndSealEncrypt(t *testing.T) {
	ctx := t.Context()
	person := newMailbox("person", testkit.Random("person"))
	long := strings.Repeat("words of a long message, ", 2400)
	// A rumor of 60,000 bytes of text has a seal of about 88,000 bytes, past NIP-44's two-byte length.
	tests := []struct {
		name         string
		maxSealed    int
		data         int
		sealing      error
		wrappingLong error
	}{
		{"by default, the most a two-byte length carries", 0, 1<<16 - 1, nil, contract.TooLarge},
		{"by default, a byte past it", 0, 1 << 16, contract.TooLarge, contract.TooLarge},
		{"a longer bound, past the two-byte length", 1 << 18, 1 << 16, nil, nil},
		{"a shorter bound", 1 << 10, 1<<10 + 1, contract.TooLarge, contract.TooLarge},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			sender := wrap.NewMailbox(sealtest.NewHolder("sender"), testkit.Random("sender"), fixedNow,
				wrap.Options{MaxSealed: test.maxSealed})
			data := []byte(strings.Repeat("a", test.data))
			if _, err := sender.Seal(ctx, data, person.PublicKey()); !errors.Is(err, test.sealing) {
				t.Errorf("sealing %d bytes: got %v, want %v", test.data, err, test.sealing)
			}
			wrapped, err := sender.Wrap(ctx, message(person.PublicKey(), long), person.PublicKey())
			if !errors.Is(err, test.wrappingLong) {
				t.Fatalf("wrapping a long message: got %v, want %v", err, test.wrappingLong)
			}
			if err != nil {
				return
			}
			if opened, err := person.Unwrap(ctx, wrapped); err != nil || opened.Rumor.Content != long {
				t.Errorf("the person opened %d bytes: %v", len(opened.Rumor.Content), err)
			}
		})
	}
}
