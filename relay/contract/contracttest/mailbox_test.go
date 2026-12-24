package contracttest_test

import (
	"context"
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/seal/sealtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// What a Mailbox takes and refuses, and how, is wrap's, and wrap's tests check it; these check what the fake adds:
// its seeds' keys, the calls it records, and OpenSealed.

var _ contract.Mailbox = (*contracttest.Mailbox)(nil)

// now is the time the tests' mailboxes date their wraps back from.
func now() time.Time {
	return time.Unix(1766572400, 0)
}

// newMailbox is the fake mailbox of seed's key, with the default limits.
func newMailbox(seed string, calls *contracttest.Calls) *contracttest.Mailbox {
	return contracttest.NewMailbox(seed, calls, now, wrap.Options{})
}

// report is the rumor the mailbox tests send: a private message to the report key, made up for them.
func report(to string) nostr.Event {
	return nostr.Event{CreatedAt: 1766570000, Kind: 14, Tags: [][]string{{"p", to}}, Content: "a report"}
}

func TestMailboxRoundTripsAGiftWrap(t *testing.T) {
	var calls contracttest.Calls
	reporter := newMailbox("reporter", &calls)
	reports := newMailbox("report key", &calls)
	ctx := t.Context()

	wrapped, err := reporter.Wrap(ctx, report(reports.PublicKey()), reports.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	raw, err := json.Marshal(wrapped)
	if err != nil {
		t.Fatal(err)
	}
	if parsed, err := nostr.ParseEvent(raw); err != nil || parsed.Verify() != nil {
		t.Fatalf("the wrap isn't an event a relay keeps: %v", err)
	}
	if wrapped.Kind != 1059 || !slices.Equal(wrapped.TagValues("p"), []string{reports.PublicKey()}) {
		t.Errorf("wrap: kind %d, p %v", wrapped.Kind, wrapped.TagValues("p"))
	}
	if wrapped.PubKey == reporter.PublicKey() {
		t.Error("the wrap names its sender")
	}

	opened, err := reports.Unwrap(ctx, wrapped)
	if err != nil {
		t.Fatal(err)
	}
	if opened.Seal.Kind != 13 || opened.Seal.PubKey != reporter.PublicKey() || opened.Seal.Verify() != nil {
		t.Errorf("seal: kind %d from %s, verify %v", opened.Seal.Kind, opened.Seal.PubKey, opened.Seal.Verify())
	}
	rumor := opened.Rumor
	want := report(reports.PublicKey())
	if rumor.PubKey != reporter.PublicKey() || rumor.Kind != want.Kind || rumor.Content != want.Content ||
		rumor.CreatedAt != want.CreatedAt || !slices.EqualFunc(rumor.Tags, want.Tags, slices.Equal) {
		t.Errorf("rumor %+v", rumor)
	}

	wantCalls := []contracttest.Call{{Fake: "reporter", Method: "Wrap"}, {Fake: "report key", Method: "Unwrap"}}
	if got := calls.List(); !slices.Equal(got, wantCalls) {
		t.Errorf("calls %v, want %v", got, wantCalls)
	}
}

// A fake mailbox is wrap.Mailbox over its seed's key, the key nostrtest's and sealtest's seeds give: with the same
// time and options it makes the same wrap and payload, and it keeps the limits the options set.
func TestMailboxIsAMailboxOverItsSeedsKey(t *testing.T) {
	ctx := t.Context()
	options := wrap.Options{MaxSealed: 1 << 10}
	fake := contracttest.NewMailbox("operator", nil, now, options)
	command := wrap.NewMailbox(sealtest.NewHolder("operator"), testkit.Random("operator"), now, options)
	to := nostrtest.NewSigner("person").PublicKey()

	if fake.PublicKey() != nostrtest.NewSigner("operator").PublicKey() {
		t.Error("the fake's key isn't its seed's")
	}
	fakeWrap, fakeErr := fake.Wrap(ctx, report(to), to)
	commandWrap, commandErr := command.Wrap(ctx, report(to), to)
	if fakeErr != nil || commandErr != nil || !reflect.DeepEqual(fakeWrap, commandWrap) {
		t.Errorf("the fake wraps otherwise: %v, %v", fakeErr, commandErr)
	}
	data := []byte(`{"cases":[]}`)
	fakeSealed, fakeErr := fake.Seal(ctx, data, to)
	commandSealed, commandErr := command.Seal(ctx, data, to)
	if fakeErr != nil || commandErr != nil || fakeSealed != commandSealed {
		t.Errorf("the fake seals otherwise: %v, %v", fakeErr, commandErr)
	}
	if _, err := fake.Seal(ctx, []byte(strings.Repeat("a", 1<<10+1)), to); !errors.Is(err, contract.TooLarge) {
		t.Errorf("sealing past the limit the options set: %v", err)
	}
}

func TestMailboxSealsBytesToAKey(t *testing.T) {
	ctx := t.Context()
	operator := newMailbox("operator", nil)
	person := newMailbox("person", nil)
	stranger := newMailbox("stranger", nil)
	data := []byte(`{"cases":[]}`)

	payload, err := operator.Seal(ctx, data, person.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	if opened, err := person.OpenSealed(ctx, payload, operator.PublicKey()); err != nil || string(opened) != string(data) {
		t.Errorf("opened %q: %v", opened, err)
	}
	tests := []struct {
		name    string
		opener  *contracttest.Mailbox
		payload string
		from    string
		want    error
	}{
		{"by a stranger", stranger, payload, operator.PublicKey(), seal.AuthenticationFailed},
		{"from another key", person, payload, stranger.PublicKey(), seal.AuthenticationFailed},
		{"text that isn't a payload", person, "not a payload", operator.PublicKey(), seal.MalformedPayload},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := test.opener.OpenSealed(ctx, test.payload, test.from); !errors.Is(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}

func TestMailboxRecordsACallOnAnEndedContextAndRefusesIt(t *testing.T) {
	var calls contracttest.Calls
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	operator := newMailbox("operator", &calls)
	to := nostrtest.NewSigner("person").PublicKey()
	if _, err := operator.Wrap(ctx, report(to), to); !errors.Is(err, context.Canceled) {
		t.Errorf("wrap: %v", err)
	}
	if _, err := operator.Unwrap(ctx, report(to)); !errors.Is(err, context.Canceled) {
		t.Errorf("unwrap: %v", err)
	}
	if _, err := operator.Seal(ctx, []byte("x"), to); !errors.Is(err, context.Canceled) {
		t.Errorf("seal: %v", err)
	}
	if got := len(calls.List()); got != 3 {
		t.Errorf("recorded %d calls, want 3", got)
	}
}

// The fake takes and refuses what a command's Mailbox does, with contract's problems, so a service tested on it
// meets the same seam once a command wires the real one.
func TestMailboxRefusesWhatAMailboxDoesntTake(t *testing.T) {
	ctx := t.Context()
	operator := newMailbox("operator", nil)
	person := newMailbox("person", nil)
	to := person.PublicKey()
	// sized is a rumor whose JSON, as Wrap writes it, is length bytes.
	sized := func(length int) nostr.Event {
		rumor := report(to)
		rumor.PubKey, rumor.ID, rumor.Content = operator.PublicKey(), zeros(64), ""
		rumor.Content = strings.Repeat("a", length-len(rumor.MarshalRumor()))
		return rumor
	}
	wrapped, err := operator.Wrap(ctx, report(to), to)
	if err != nil {
		t.Fatal(err)
	}
	oversized := wrapped
	oversized.Content = strings.Repeat("A", 1<<20)

	tests := []struct {
		name string
		call func() error
		want error
	}{
		{"sealing no data", func() error { _, err := operator.Seal(ctx, nil, to); return err }, contract.NothingToSeal},
		{"sealing data that isn't UTF-8", func() error {
			_, err := operator.Seal(ctx, []byte{0xff}, to)
			return err
		}, contract.NotText},
		{"sealing 65,535 bytes", func() error {
			_, err := operator.Seal(ctx, []byte(strings.Repeat("a", 1<<16-1)), to)
			return err
		}, nil},
		{"sealing 65,536 bytes", func() error {
			_, err := operator.Seal(ctx, []byte(strings.Repeat("a", 1<<16)), to)
			return err
		}, contract.TooLarge},
		{"wrapping a rumor that isn't UTF-8", func() error {
			rumor := report(to)
			rumor.Content = "\xff"
			_, err := operator.Wrap(ctx, rumor, to)
			return err
		}, contract.NotText},
		{"wrapping a rumor of 40,960 bytes", func() error { _, err := operator.Wrap(ctx, sized(40960), to); return err },
			nil},
		{"wrapping a rumor of 40,961 bytes", func() error { _, err := operator.Wrap(ctx, sized(40961), to); return err },
			contract.TooLarge},
		{"unwrapping more than 1 MiB", func() error { _, err := person.Unwrap(ctx, oversized); return err },
			contract.TooLarge},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if err := test.call(); !errors.Is(err, test.want) || (test.want == nil && err != nil) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}
