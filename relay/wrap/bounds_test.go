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

// openedBound is the MaxOpened the bound tests set: 64 KiB, a sixteenth of the default.
const openedBound = 64 << 10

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
		wrap.Options{MaxOpened: openedBound})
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
	large := strings.Repeat("A", 16*openedBound)
	tests := []struct {
		name string
		wrap nostr.Event
	}{
		{"a large content", grown(func(e *nostr.Event) { e.Content = large })},
		{"a large tag", grown(func(e *nostr.Event) { e.Tags = append(e.Tags, []string{"t", large}) })},
		{"many small tags", grown(func(e *nostr.Event) {
			for range openedBound / 4 {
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
			if allocated >= openedBound {
				t.Errorf("refusing it allocated %d bytes, past the %d the mailbox opens", allocated, openedBound)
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

// MaxOpened's doc gives the rule a mailbox that opens rumors of up to n bytes of JSON sets it by: a wrap holds the
// rumor encrypted twice, each time padded and in base64, so it takes from 16n/9 to 25n/9 bytes, and up to 1 KiB more.
// The rumors are at the lengths where NIP-44's padding adds least and most.
func TestMaxOpenedOfTheLargestRumorAMailboxOpens(t *testing.T) {
	ctx := t.Context()
	sender := wrap.NewMailbox(sealtest.NewHolder("sender"), testkit.Random("sender"), fixedNow,
		wrap.Options{MaxSealed: 1 << 20})
	person := sealtest.NewHolder("person")
	for _, length := range []int{300, 1025, 2049, 4096, 16385, 40960, 65537, 131072} {
		rumor := sent(sender.PublicKey(), person.PublicKey(), "")
		rumor.Content = strings.Repeat("a", length-len(rumor.MarshalRumor()))
		wrapped, err := sender.Wrap(ctx, rumor, person.PublicKey())
		if err != nil {
			t.Fatalf("%d bytes: %v", length, err)
		}
		for _, bound := range []struct {
			maxOpened int
			want      error
		}{
			{25*length/9 + 1024, nil},
			{16 * length / 9, contract.TooLarge},
		} {
			opening := wrap.NewMailbox(person, testkit.Random("person"), fixedNow,
				wrap.Options{MaxOpened: bound.maxOpened})
			if _, err := opening.Unwrap(ctx, wrapped); !errors.Is(err, bound.want) || (bound.want == nil && err != nil) {
				t.Errorf("a rumor of %d bytes with MaxOpened %d: got %v, want %v", length, bound.maxOpened, err,
					bound.want)
			}
		}
	}
}
