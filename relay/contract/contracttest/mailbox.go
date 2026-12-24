package contracttest

import (
	"context"
	"time"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/seal/sealtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// Mailbox is a contract.Mailbox for tests: wrap.Mailbox, the one a command wires, over the key a seed works out, as
// sealtest.NewHolder works keys out, so a test names its mailboxes ("operator", "report key"), their keys are the
// same on every run, and what a mailbox takes and refuses, with which problems and within which limits, is what a
// command's mailbox takes and refuses. It reads its randomness from testkit.Random(seed), so its wraps and payloads
// are the same on every run, and records each call under its seed.
//
// A test reads what a service wrapped by unwrapping it with the recipient's Mailbox, and what it sealed with the
// recipient's OpenSealed. A wrap a mailbox refuses is an event of another kind, or a wrap made for another key; one
// forged inside is built with sealtest's holders, as wrap's tests build them.
type Mailbox struct {
	name    string
	holder  *sealtest.Holder
	mailbox *wrap.Mailbox
	opening seal.Limits
	calls   *Calls
}

// NewMailbox makes the mailbox of the key seed works out, of 32 bytes at most, which wraps, opens and seals as
// wrap.Mailbox does with options, dating each seal and wrap up to options.DateSpread before the time now gives.
// calls, when it isn't nil, records each call beside the test's other fakes'.
func NewMailbox(seed string, calls *Calls, now func() time.Time, options wrap.Options) *Mailbox {
	holder := sealtest.NewHolder(seed)
	return &Mailbox{
		name:    seed,
		holder:  holder,
		mailbox: wrap.NewMailbox(holder, testkit.Random(seed), now, options),
		opening: seal.Limits{MaxDecrypted: options.MaxSealed},
		calls:   calls,
	}
}

// PublicKey is the mailbox's key, as 64 lowercase hex digits.
func (m *Mailbox) PublicKey() string {
	return m.mailbox.PublicKey()
}

// Unwrap opens a wrap made for the mailbox's key, as contract.Mailbox and wrap.Mailbox say.
func (m *Mailbox) Unwrap(ctx context.Context, wrap nostr.Event) (contract.Unwrapped, error) {
	m.calls.record(m.name, "Unwrap")
	return m.mailbox.Unwrap(ctx, wrap)
}

// Wrap makes the wrap that carries rumor to the key to, as contract.Mailbox and wrap.Mailbox say.
func (m *Mailbox) Wrap(ctx context.Context, rumor nostr.Event, to string) (nostr.Event, error) {
	m.calls.record(m.name, "Wrap")
	return m.mailbox.Wrap(ctx, rumor, to)
}

// Seal seals data to the key to, as contract.Mailbox and wrap.Mailbox say.
func (m *Mailbox) Seal(ctx context.Context, data []byte, to string) (string, error) {
	m.calls.record(m.name, "Seal")
	return m.mailbox.Seal(ctx, data, to)
}

// OpenSealed opens a payload the key from sealed to this mailbox's key, as its holder would, and returns the data. It
// returns seal's errors for a payload it can't open, such as seal.AuthenticationFailed for one sealed to another key
// or by another than from. It isn't part of contract.Mailbox, and records no call.
func (m *Mailbox) OpenSealed(ctx context.Context, payload, from string) ([]byte, error) {
	key, err := m.holder.ConversationKey(ctx, from)
	if err != nil {
		return nil, err
	}
	text, err := key.WithLimits(m.opening).Decrypt(payload)
	if err != nil {
		return nil, err
	}
	return []byte(text), nil
}
