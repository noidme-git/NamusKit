package contracttest

import (
	"context"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"strings"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The problems the fakes give beside contract's.
const (
	// Unopenable is a gift wrap or a sealed payload a fake Mailbox can't open: one no fake made, or one forged, such
	// as a seal around a rumor whose author isn't the seal's signer.
	Unopenable strict.Problem = "not a wrap or a payload a fake mailbox opens"
)

// The kinds of NIP-59's seal and gift wrap.
const (
	sealKind nostr.Kind = 13
	wrapKind nostr.Kind = 1059
)

// Mailbox is a fake contract.Mailbox for the key a seed works out, as nostrtest.NewSigner works keys out, so a test
// names its mailboxes ("operator", "report key") and their keys are the same on every run. It records each call
// under its seed.
//
// It encrypts nothing. A wrap's content is its seal's JSON, as nostr.Event writes it, and the seal's content is the
// rumor's, with an empty sig, so any fake Mailbox opens what another made for its key, and a test may build one by
// hand, a forged one too. Its seals and wraps are signed, so a relay keeps them: each seal by the mailbox's key, and
// every wrap by one throwaway key, the seed "contracttest wrap"'s. A sealed payload is base64 of JSON that names both
// keys and holds the bytes, which OpenSealed opens.
type Mailbox struct {
	name    string
	signer  nostrtest.Signer
	wrapper nostrtest.Signer
	calls   *Calls
}

// NewMailbox makes the fake mailbox of the key seed works out. calls, when it isn't nil, records each call beside
// the test's other fakes'.
func NewMailbox(seed string, calls *Calls) *Mailbox {
	return &Mailbox{
		name:    seed,
		signer:  nostrtest.NewSigner(seed),
		wrapper: nostrtest.NewSigner("contracttest wrap"),
		calls:   calls,
	}
}

// PublicKey is the mailbox's key, as 64 lowercase hex digits.
func (m *Mailbox) PublicKey() string {
	return m.signer.PublicKey()
}

// Unwrap opens a wrap made for the mailbox's key, as contract.Mailbox says. It returns ctx's error when ctx has
// ended; NotForThisKey for a wrap made for another key; nostr's WrongID or BadSignature for a wrap or a seal someone
// changed; and Unopenable for one of another kind, or that holds no seal or rumor as the fakes write them, or whose
// rumor's author isn't the seal's.
func (m *Mailbox) Unwrap(ctx context.Context, wrap nostr.Event) (contract.Unwrapped, error) {
	m.calls.record(m.name, "Unwrap")
	if err := ctx.Err(); err != nil {
		return contract.Unwrapped{}, err
	}
	if wrap.Kind != wrapKind {
		return contract.Unwrapped{}, Unopenable
	}
	if to := wrap.TagValues("p"); len(to) != 1 || to[0] != m.PublicKey() {
		return contract.Unwrapped{}, contract.NotForThisKey
	}
	if err := wrap.Verify(); err != nil {
		return contract.Unwrapped{}, err
	}
	seal, err := nostr.ParseEvent([]byte(wrap.Content))
	if err != nil || seal.Kind != sealKind {
		return contract.Unwrapped{}, Unopenable
	}
	if err := seal.Verify(); err != nil {
		return contract.Unwrapped{}, err
	}
	rumor, isRumor := parseRumor(seal.Content)
	if !isRumor || rumor.PubKey != seal.PubKey {
		return contract.Unwrapped{}, Unopenable
	}
	return contract.Unwrapped{Seal: seal, Rumor: rumor}, nil
}

// Wrap makes the wrap that carries rumor to the key to, as contract.Mailbox says, and as the fakes write wraps. It
// returns ctx's error when ctx has ended.
func (m *Mailbox) Wrap(ctx context.Context, rumor nostr.Event, to string) (nostr.Event, error) {
	m.calls.record(m.name, "Wrap")
	if err := ctx.Err(); err != nil {
		return nostr.Event{}, err
	}
	if !isKey(to) {
		return nostr.Event{}, nostr.NotLowercaseHex
	}
	rumor.PubKey, rumor.Sig = m.PublicKey(), ""
	if rumor.Tags == nil {
		rumor.Tags = [][]string{}
	}
	rumor.ID = rumor.ComputeID()
	rumorJSON, _ := rumor.MarshalJSON()
	seal, err := m.signer.Sign(ctx, nostr.Event{CreatedAt: rumor.CreatedAt, Kind: sealKind, Content: string(rumorJSON)})
	if err != nil {
		return nostr.Event{}, err
	}
	sealJSON, _ := seal.MarshalJSON()
	return m.wrapper.Sign(ctx, nostr.Event{CreatedAt: rumor.CreatedAt, Kind: wrapKind, Tags: [][]string{{"p", to}},
		Content: string(sealJSON)})
}

// sealed is a fake's sealed payload, before base64.
type sealed struct {
	From string `json:"from"`
	To   string `json:"to"`
	Data []byte `json:"data"`
}

// Seal seals data to the key to, as contract.Mailbox says, and as the fakes write payloads. It returns ctx's error
// when ctx has ended.
func (m *Mailbox) Seal(ctx context.Context, data []byte, to string) (string, error) {
	m.calls.record(m.name, "Seal")
	if err := ctx.Err(); err != nil {
		return "", err
	}
	if !isKey(to) {
		return "", nostr.NotLowercaseHex
	}
	payload, err := json.Marshal(sealed{From: m.PublicKey(), To: to, Data: data})
	if err != nil {
		return "", err
	}
	return base64.StdEncoding.EncodeToString(payload), nil
}

// OpenSealed opens a payload a fake Mailbox sealed to this mailbox's key, as its holder would, and returns the bytes
// and the key that sealed them. It returns NotForThisKey for a payload sealed to another key, and Unopenable for text
// that isn't a payload a fake sealed. It isn't part of contract.Mailbox, and records no call.
func (m *Mailbox) OpenSealed(payload string) (data []byte, from string, err error) {
	raw, err := base64.StdEncoding.DecodeString(payload)
	if err != nil {
		return nil, "", Unopenable
	}
	var opened sealed
	if err := strict.Decode(raw, &opened); err != nil || !isKey(opened.From) {
		return nil, "", Unopenable
	}
	if opened.To != m.PublicKey() {
		return nil, "", contract.NotForThisKey
	}
	return opened.Data, opened.From, nil
}

// rumorWire is a rumor as the fakes write it: an event with an empty sig, which nostr.ParseEvent refuses.
type rumorWire struct {
	ID        string     `json:"id"`
	PubKey    string     `json:"pubkey"`
	CreatedAt int64      `json:"created_at"`
	Kind      nostr.Kind `json:"kind"`
	Tags      [][]string `json:"tags"`
	Content   string     `json:"content"`
	Sig       string     `json:"sig"`
}

// parseRumor reads a rumor as the fakes write it, and reports whether it is one: an event with every key, an empty
// sig and the ID its fields give.
func parseRumor(text string) (nostr.Event, bool) {
	var wire rumorWire
	if err := strict.Decode([]byte(text), &wire); err != nil || wire.Sig != "" || wire.Tags == nil {
		return nostr.Event{}, false
	}
	rumor := nostr.Event{ID: wire.ID, PubKey: wire.PubKey, CreatedAt: wire.CreatedAt, Kind: wire.Kind, Tags: wire.Tags,
		Content: wire.Content}
	return rumor, rumor.ID == rumor.ComputeID()
}

// isKey reports whether text is a public key as Nostr writes one: 64 lowercase hex digits.
func isKey(text string) bool {
	_, err := hex.DecodeString(text)
	return len(text) == 64 && err == nil && strings.ToLower(text) == text
}
