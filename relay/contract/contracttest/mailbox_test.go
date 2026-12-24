package contracttest_test

import (
	"context"
	"encoding/json"
	"errors"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
)

var _ contract.Mailbox = (*contracttest.Mailbox)(nil)

// report is the rumor the mailbox tests send: a private message to the report key, made up for them.
func report(to string) nostr.Event {
	return nostr.Event{CreatedAt: 1766570000, Kind: 14, Tags: [][]string{{"p", to}}, Content: "a report"}
}

func TestMailboxRoundTripsAGiftWrap(t *testing.T) {
	var calls contracttest.Calls
	reporter := contracttest.NewMailbox("reporter", &calls)
	reports := contracttest.NewMailbox("report key", &calls)
	ctx := t.Context()

	wrap, err := reporter.Wrap(ctx, report(reports.PublicKey()), reports.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	raw, err := json.Marshal(wrap)
	if err != nil {
		t.Fatal(err)
	}
	if parsed, err := nostr.ParseEvent(raw); err != nil || parsed.Verify() != nil {
		t.Fatalf("the wrap isn't an event a relay keeps: %v", err)
	}
	if wrap.Kind != 1059 || !slices.Equal(wrap.TagValues("p"), []string{reports.PublicKey()}) {
		t.Errorf("wrap: kind %d, p %v", wrap.Kind, wrap.TagValues("p"))
	}
	if wrap.PubKey == reporter.PublicKey() {
		t.Error("the wrap names its sender")
	}

	opened, err := reports.Unwrap(ctx, wrap)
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
	if rumor.ID != rumor.ComputeID() || rumor.Sig != "" {
		t.Errorf("rumor: id %s, sig %q; want its computed id and no signature", rumor.ID, rumor.Sig)
	}

	wantCalls := []contracttest.Call{{Fake: "reporter", Method: "Wrap"}, {Fake: "report key", Method: "Unwrap"}}
	if got := calls.List(); !slices.Equal(got, wantCalls) {
		t.Errorf("calls %v, want %v", got, wantCalls)
	}
}

func TestMailboxRefusesAWrapForAnotherKey(t *testing.T) {
	reporter := contracttest.NewMailbox("reporter", nil)
	reports := contracttest.NewMailbox("report key", nil)
	operator := contracttest.NewMailbox("operator", nil)
	wrap, err := reporter.Wrap(t.Context(), report(reports.PublicKey()), reports.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := operator.Unwrap(t.Context(), wrap); !errors.Is(err, contract.NotForThisKey) {
		t.Errorf("the operator's mailbox opened the report key's wrap: %v", err)
	}
}

func TestMailboxRefusesWhatItCantOpen(t *testing.T) {
	ctx := t.Context()
	reporter := contracttest.NewMailbox("reporter", nil)
	reports := contracttest.NewMailbox("report key", nil)
	wrap, err := reporter.Wrap(ctx, report(reports.PublicKey()), reports.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	// forged wraps a seal mallory signed around a rumor that names someone else as its author.
	forged := func() nostr.Event {
		mallory := nostrtest.NewSigner("mallory")
		rumor := report(reports.PublicKey())
		rumor.PubKey = reporter.PublicKey()
		rumor.Tags = [][]string{{"p", reports.PublicKey()}}
		rumor.ID = rumor.ComputeID()
		rumorJSON, _ := json.Marshal(rumor)
		seal, err := mallory.Sign(ctx, nostr.Event{CreatedAt: rumor.CreatedAt, Kind: 13, Content: string(rumorJSON)})
		if err != nil {
			t.Fatal(err)
		}
		sealJSON, _ := json.Marshal(seal)
		forged, err := nostrtest.NewSigner("throwaway").Sign(ctx, nostr.Event{CreatedAt: rumor.CreatedAt, Kind: 1059,
			Tags: [][]string{{"p", reports.PublicKey()}}, Content: string(sealJSON)})
		if err != nil {
			t.Fatal(err)
		}
		return forged
	}
	resign := func(change func(*nostr.Event)) nostr.Event {
		changed := wrap
		changed.Tags = slices.Clone(wrap.Tags)
		change(&changed)
		signed, err := nostrtest.NewSigner("throwaway").Sign(ctx, changed)
		if err != nil {
			t.Fatal(err)
		}
		return signed
	}
	cancelled, cancel := context.WithCancel(ctx)
	cancel()

	tests := []struct {
		name string
		ctx  context.Context
		wrap nostr.Event
		want error
	}{
		{"another kind", ctx, resign(func(e *nostr.Event) { e.Kind = 4 }), contracttest.Unopenable},
		{"no p", ctx, resign(func(e *nostr.Event) { e.Tags = nil }), contract.NotForThisKey},
		{"two p", ctx, resign(func(e *nostr.Event) {
			e.Tags = append(e.Tags, []string{"p", reports.PublicKey()})
		}), contract.NotForThisKey},
		{"a wrap someone changed", ctx, func() nostr.Event { changed := wrap; changed.Content += " "; return changed }(),
			nostr.WrongID},
		{"a seal that isn't an event", ctx, resign(func(e *nostr.Event) { e.Content = "{}" }), contracttest.Unopenable},
		{"a seal signed for another author's rumor", ctx, forged(), contracttest.Unopenable},
		{"an ended context", cancelled, wrap, context.Canceled},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := reports.Unwrap(test.ctx, test.wrap); !errors.Is(err, test.want) {
				t.Errorf("got %v, want %v", err, test.want)
			}
		})
	}
}

func TestMailboxSealsBytesToAKey(t *testing.T) {
	ctx := t.Context()
	operator := contracttest.NewMailbox("operator", nil)
	person := contracttest.NewMailbox("person", nil)
	stranger := contracttest.NewMailbox("stranger", nil)
	data := []byte(`{"cases":[]}`)

	payload, err := operator.Seal(ctx, data, person.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	opened, from, err := person.OpenSealed(payload)
	if err != nil || string(opened) != string(data) || from != operator.PublicKey() {
		t.Errorf("opened %q from %s: %v", opened, from, err)
	}
	if _, _, err := stranger.OpenSealed(payload); !errors.Is(err, contract.NotForThisKey) {
		t.Errorf("a stranger opened it: %v", err)
	}
	if _, _, err := person.OpenSealed("not a payload"); !errors.Is(err, contracttest.Unopenable) {
		t.Errorf("opened text that isn't a payload: %v", err)
	}
}

func TestMailboxRefusesAKeyThatIsntOne(t *testing.T) {
	ctx := t.Context()
	operator := contracttest.NewMailbox("operator", nil)
	for _, key := range []string{"", "npub1xyz", "AB" + zeros(62), zeros(63)} {
		if _, err := operator.Wrap(ctx, report(key), key); !errors.Is(err, nostr.NotLowercaseHex) {
			t.Errorf("wrap to %q: %v", key, err)
		}
		if _, err := operator.Seal(ctx, []byte("x"), key); !errors.Is(err, nostr.NotLowercaseHex) {
			t.Errorf("seal to %q: %v", key, err)
		}
	}
}
