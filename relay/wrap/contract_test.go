package wrap_test

import (
	"context"
	"errors"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/seal/sealtest"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// The cases contract.Mailbox's fake passes (contracttest's mailbox tests), run against the real Mailbox, with real
// keys and real encryption, so a service tested on the fake meets the same seam when a command wires this one.

var _ contract.Mailbox = (*wrap.Mailbox)(nil)

// report is the rumor these tests send to the report key, as contracttest's mailbox tests send it.
func report(to string) nostr.Event {
	return nostr.Event{CreatedAt: 1766570000, Kind: 14, Tags: [][]string{{"p", to}}, Content: "a report"}
}

// A relay gives each key role a mailbox of its own: the operator's, which signs notices, and the report key's, which
// can be replaced on its own. Each opens only the mail made for its own key.
func TestEachRoleOpensOnlyItsOwnMail(t *testing.T) {
	ctx := t.Context()
	reporter := newMailbox("reporter", testkit.Random("reporter"))
	reports := newMailbox("report key", testkit.Random("report key"))
	operator := newMailbox("operator", testkit.Random("operator"))
	toReports, err := reporter.Wrap(ctx, report(reports.PublicKey()), reports.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	toOperator, err := reporter.Wrap(ctx, message(operator.PublicKey(), "an appeal"), operator.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	tests := []struct {
		name    string
		mailbox *wrap.Mailbox
		wrap    nostr.Event
		content string // "": refused as another key's
	}{
		{"the report key opens a report", reports, toReports, "a report"},
		{"the operator's key doesn't open a report", operator, toReports, ""},
		{"the operator's key opens an appeal", operator, toOperator, "an appeal"},
		{"the report key doesn't open an appeal", reports, toOperator, ""},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			opened, err := test.mailbox.Unwrap(ctx, test.wrap)
			if test.content == "" {
				if !errors.Is(err, contract.NotForThisKey) {
					t.Errorf("got %v, want %v", err, contract.NotForThisKey)
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			if opened.Rumor.Content != test.content || opened.Seal.PubKey != reporter.PublicKey() {
				t.Errorf("opened %q from %s; want %q from the reporter", opened.Rumor.Content, opened.Seal.PubKey,
					test.content)
			}
		})
	}
}

func TestMailboxRefusesWhatItCantOpen(t *testing.T) {
	ctx := t.Context()
	reporter := newMailbox("reporter", testkit.Random("reporter"))
	reports := newMailbox("report key", testkit.Random("report key"))
	wrapped, err := reporter.Wrap(ctx, report(reports.PublicKey()), reports.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	resign := func(change func(*nostr.Event)) nostr.Event {
		changed := wrapped
		changed.Tags = slices.Clone(wrapped.Tags)
		change(&changed)
		signed, err := sealtest.NewHolder("throwaway").Sign(ctx, changed)
		if err != nil {
			t.Fatal(err)
		}
		return signed
	}
	edit := func(change func(*nostr.Event)) nostr.Event {
		changed := wrapped
		change(&changed)
		return changed
	}
	cancelled, cancel := context.WithCancel(ctx)
	cancel()

	tests := []struct {
		name string
		ctx  context.Context
		wrap nostr.Event
		want error
	}{
		{"another kind", ctx, resign(func(e *nostr.Event) { e.Kind = 4 }), wrap.NotAGiftWrap},
		{"no p", ctx, resign(func(e *nostr.Event) { e.Tags = nil }), contract.NotForThisKey},
		{"two p", ctx, resign(func(e *nostr.Event) {
			e.Tags = append(e.Tags, []string{"p", reports.PublicKey()})
		}), contract.NotForThisKey},
		{"a wrap someone changed", ctx, edit(func(e *nostr.Event) { e.Content += " " }), nostr.WrongID},
		{"a wrap whose signature isn't its signer's", ctx, edit(func(e *nostr.Event) {
			e.Sig = otherHexDigit(e.Sig[0]) + e.Sig[1:]
		}), nostr.BadSignature},
		{"a wrap signed again by another key", ctx, resign(func(*nostr.Event) {}), seal.AuthenticationFailed},
		{"a seal that isn't a payload", ctx, resign(func(e *nostr.Event) { e.Content = "{}" }), seal.MalformedPayload},
		{"an ended context", cancelled, wrapped, context.Canceled},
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
	operator := newMailbox("operator", testkit.Random("sealing"))
	person, stranger := sealtest.NewHolder("person"), sealtest.NewHolder("stranger")
	data := []byte(`{"cases":[]}`)

	payload, err := operator.Seal(ctx, data, person.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	opening, err := person.ConversationKey(ctx, operator.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	if opened, err := opening.Decrypt(payload); err != nil || opened != string(data) {
		t.Errorf("the person opened %q: %v", opened, err)
	}
	strangers, err := stranger.ConversationKey(ctx, operator.PublicKey())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := strangers.Decrypt(payload); !errors.Is(err, seal.AuthenticationFailed) {
		t.Errorf("a stranger opened it: %v", err)
	}

	for _, refused := range []struct {
		name string
		data []byte
		want []error // contract's problem, which a service branches on, and seal's beside it
	}{
		{"no data", nil, []error{contract.NothingToSeal, seal.PlaintextLength}},
		{"data that isn't UTF-8, which NIP-44 doesn't encrypt", []byte{0xff, 0xfe},
			[]error{contract.NotText, seal.NotText}},
		{"a byte past 65,535, the most it seals by default", []byte(strings.Repeat("a", 1<<16)),
			[]error{contract.TooLarge, seal.PlaintextLength}},
	} {
		_, err := operator.Seal(ctx, refused.data, person.PublicKey())
		for _, want := range refused.want {
			if !errors.Is(err, want) {
				t.Errorf("%s: got %v, want %v", refused.name, err, want)
			}
		}
	}
}

func TestMailboxRefusesAKeyThatIsntOne(t *testing.T) {
	ctx := t.Context()
	operator := newMailbox("operator", testkit.Random("keys"))
	tests := []struct {
		name, key string
		want      error
	}{
		{"none", "", nostr.NotLowercaseHex},
		{"an npub", "npub1xyz", nostr.NotLowercaseHex},
		{"upper case", "AB" + strings.Repeat("0", 62), nostr.NotLowercaseHex},
		{"63 digits", strings.Repeat("0", 63), nostr.NotLowercaseHex},
		{"no point's x, past the field", strings.Repeat("f", 64), seal.NotAPublicKey},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := operator.Wrap(ctx, report(test.key), test.key); !errors.Is(err, test.want) {
				t.Errorf("wrap: got %v, want %v", err, test.want)
			}
			if _, err := operator.Seal(ctx, []byte("x"), test.key); !errors.Is(err, test.want) {
				t.Errorf("seal: got %v, want %v", err, test.want)
			}
		})
	}
}

// Wrap sends only a rumor its recipient's reader takes, as nostr.ParseRumor reads one.
func TestWrapRefusesARumorNoOneReads(t *testing.T) {
	ctx := t.Context()
	reporter := newMailbox("reporter", testkit.Random("reporter"))
	to := sealtest.NewHolder("report key").PublicKey()
	tests := []struct {
		name     string
		change   func(*nostr.Event)
		refusals strict.Errors // nostr.ParseRumor's, or nil for problem alone
		problem  error
	}{
		{"a tag with no name", func(e *nostr.Event) { e.Tags = append(e.Tags, []string{}) },
			strict.Errors{{Path: "$.tags[1]", Problem: nostr.UnnamedTag}}, nil},
		{"a kind past 65,535", func(e *nostr.Event) { e.Kind = 65536 },
			strict.Errors{{Path: "$.kind", Problem: nostr.OutOfRange}}, nil},
		{"content that isn't UTF-8", func(e *nostr.Event) { e.Content = "bad \xff" }, nil, contract.NotText},
		{"a tag that isn't UTF-8", func(e *nostr.Event) { e.Tags = append(e.Tags, []string{"t", "\xc3"}) }, nil,
			contract.NotText},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			rumor := report(to)
			test.change(&rumor)
			_, err := reporter.Wrap(ctx, rumor, to)
			var refusals strict.Errors
			if test.refusals != nil && (!errors.As(err, &refusals) || !reflect.DeepEqual(refusals, test.refusals)) {
				t.Errorf("got %v, want %v", err, test.refusals)
			}
			if test.problem != nil && !errors.Is(err, test.problem) {
				t.Errorf("got %v, want %v", err, test.problem)
			}
		})
	}
}

func TestMailboxCallsEndWithTheirContext(t *testing.T) {
	cancelled, cancel := context.WithCancel(t.Context())
	cancel()
	operator := newMailbox("operator", testkit.Random("context"))
	to := sealtest.NewHolder("person").PublicKey()
	if _, err := operator.Wrap(cancelled, report(to), to); !errors.Is(err, context.Canceled) {
		t.Errorf("wrap: %v", err)
	}
	if _, err := operator.Seal(cancelled, []byte("x"), to); !errors.Is(err, context.Canceled) {
		t.Errorf("seal: %v", err)
	}
}

// Wrap takes a rumor whose seal fits what the mailbox seals, 65,535 bytes by default: a seal's JSON holds its rumor's
// JSON padded and in base64, so by default the largest rumor Wrap takes is 40,960 bytes of JSON, and a byte more
// makes a seal of 65,971 bytes, which it refuses with TooLarge, beside seal's PlaintextLength.
func TestWrapTakesARumorWhoseSealFitsWhatItSeals(t *testing.T) {
	ctx := t.Context()
	sender := newMailbox("sender", testkit.Random("sender"))
	person := newMailbox("person", testkit.Random("person"))
	// sized is a message to the person whose rumor's JSON, as Wrap writes it, is length bytes.
	sized := func(length int) nostr.Event {
		rumor := sent(sender.PublicKey(), person.PublicKey(), "")
		rumor.Content = strings.Repeat("a", length-len(rumor.MarshalRumor()))
		return rumor
	}
	tests := []struct {
		name   string
		length int
		want   []error
	}{
		{"40,960 bytes", 40960, nil},
		{"40,961 bytes", 40961, []error{contract.TooLarge, seal.PlaintextLength}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			rumor := sized(test.length)
			wrapped, err := sender.Wrap(ctx, rumor, person.PublicKey())
			for _, want := range test.want {
				if !errors.Is(err, want) {
					t.Errorf("got %v, want %v", err, want)
				}
			}
			if test.want != nil {
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			if opened, err := person.Unwrap(ctx, wrapped); err != nil || opened.Rumor.Content != rumor.Content {
				t.Errorf("the person opened %d bytes: %v", len(opened.Rumor.Content), err)
			}
		})
	}
}
