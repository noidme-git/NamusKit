package wrap

import (
	"bytes"
	"context"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"math/rand/v2"
	"sync"
	"time"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/seal"
)

// The kinds of NIP-59's two signed layers.
const (
	sealKind     nostr.Kind = 13
	giftWrapKind nostr.Kind = 1059
)

// Options are how a Mailbox wraps and opens. A field of zero or below takes its default.
type Options struct {
	// DateSpread is how far before now the seal's and the wrap's dates may be set, each at random, in whole seconds:
	// two days by default, as NIP-59 suggests. A relay that refuses events older than a limit of its own needs a
	// spread below it.
	DateSpread time.Duration
	// MaxSealed is the longest text Wrap and Seal encrypt in one NIP-44 payload, in bytes: a rumor's JSON, a seal's,
	// or the data given to Seal; longer text is refused with contract.TooLarge. 65,535 by default, which every NIP-44
	// version 2 reader opens; a longer text is written with NIP-44's six-byte length, which older readers can't open.
	// A seal holds its rumor's JSON padded, by up to a quarter, and in base64, which takes four thirds, so the seal
	// is the longer: by default the largest rumor Wrap takes is 40,960 bytes of JSON.
	MaxSealed int
	// MaxOpened is the largest gift wrap Unwrap opens, in bytes of its content and its tags as JSON writes them
	// unescaped: 1 MiB by default. A larger one is refused with contract.TooLarge before any of it is hashed or
	// decrypted, and every layer inside is smaller still, so what opening a wrap allocates grows with this bound, not
	// with the wrap. A wrap holds its rumor's JSON encrypted twice, each time padded, by up to a quarter, and in
	// base64, which takes four thirds, so a rumor of n bytes makes a wrap of 16n/9 to 25n/9 bytes and up to 1 KiB
	// more. A mailbox that opens rumors of up to n bytes sets MaxOpened to 25n/9 + 1 KiB at least, and more for the
	// tags beside the p tag that the wraps it takes may carry: a bound of n itself refuses the largest of them.
	MaxOpened int
}

// Options' defaults.
const (
	defaultDateSpread = 2 * 24 * time.Hour
	defaultMaxSealed  = 1<<16 - 1
	defaultMaxOpened  = 1 << 20
)

// oneTimeKeyTries is how many times Wrap reads 32 bytes for a one-time key before it gives up: bytes that are no
// key come from a reader that works with a chance below 2^-127, so a second try already means the reader is broken.
const oneTimeKeyTries = 4

// Mailbox is contract.Mailbox over one seal.KeyHolder: it opens the gift wraps made for the holder's key, and wraps
// and seals from it. It reads its randomness, which makes each wrap's one-time key, NIP-44's nonces and the dates,
// from the reader it was made with, one call at a time, so several goroutines may use it at once when its holder and
// its now allow that.
type Mailbox struct {
	holder    seal.KeyHolder
	random    io.Reader
	reading   sync.Mutex
	now       func() time.Time
	spread    int64
	maxSealed int
	maxOpened int
}

// NewMailbox makes the mailbox of holder's key, with options. random gives its randomness: crypto/rand's Reader in a
// command, a reader that gives the same bytes on every run in a test. now gives the time a wrap's dates are set
// back from.
func NewMailbox(holder seal.KeyHolder, random io.Reader, now func() time.Time, options Options) *Mailbox {
	spread := options.DateSpread
	if spread <= 0 {
		spread = defaultDateSpread
	}
	return &Mailbox{
		holder:    holder,
		random:    random,
		now:       now,
		spread:    int64(spread / time.Second),
		maxSealed: positiveOr(options.MaxSealed, defaultMaxSealed),
		maxOpened: positiveOr(options.MaxOpened, defaultMaxOpened),
	}
}

// positiveOr is value when it's above zero, and fallback otherwise.
func positiveOr(value, fallback int) int {
	if value <= 0 {
		return fallback
	}
	return value
}

// PublicKey is the holder's key, as 64 lowercase hex digits.
func (m *Mailbox) PublicKey() string {
	return m.holder.PublicKey()
}

// Wrap makes the gift wrap that carries rumor to the key to, as contract.Mailbox says. It sets the rumor's PubKey to
// the mailbox's key, its ID to the one its fields give (ComputeID) and its Sig to none; seals the rumor's JSON
// (nostr's MarshalRumor) to to, in a seal the holder signs; and wraps the seal to to under a key made from the
// reader for this wrap alone, which signs the wrap and names to in its one p tag. The seal and the wrap are each
// dated at random up to Options.DateSpread before now.
//
// It returns nostr.NotLowercaseHex for a to that isn't 64 lowercase hex digits, and seal.NotAPublicKey for one that
// isn't a key; contract.NotText for a rumor that isn't UTF-8 text; the strict.Errors of nostr.ParseRumor for a rumor
// no one could read, such as one with a tag with no name; contract.TooLarge for a rumor, or a seal, longer than
// Options.MaxSealed; seal.NoRandomness when the reader gives too little; the holder's error; and ctx's when it has
// ended. contract's problems come with seal's beside them (seal.NotText, seal.PlaintextLength).
func (m *Mailbox) Wrap(ctx context.Context, rumor nostr.Event, to string) (nostr.Event, error) {
	if err := ctx.Err(); err != nil {
		return nostr.Event{}, err
	}
	if err := checkKey(to); err != nil {
		return nostr.Event{}, err
	}
	rumor.PubKey, rumor.Sig = m.PublicKey(), ""
	rumor.ID = rumor.ComputeID()
	rumorJSON := rumor.MarshalRumor()
	if !utf8.Valid(rumorJSON) {
		return nostr.Event{}, fmt.Errorf("rumor: %w", refused(seal.NotText, rumorJSON))
	}
	if _, err := nostr.ParseRumor(rumorJSON); err != nil {
		return nostr.Event{}, fmt.Errorf("rumor: %w", err)
	}

	var sealNonce, wrapNonce, dateSeed [32]byte
	if err := m.read(sealNonce[:], wrapNonce[:], dateSeed[:]); err != nil {
		return nostr.Event{}, err
	}
	dates := rand.New(rand.NewChaCha8(dateSeed))
	now := m.now().Unix()
	dated := func() int64 { return max(now-dates.Int64N(m.spread+1), 0) }

	sealContent, err := m.encrypt(ctx, m.holder, to, rumorJSON, sealNonce)
	if err != nil {
		return nostr.Event{}, fmt.Errorf("seal: %w", err)
	}
	sealed, err := m.holder.Sign(ctx, nostr.Event{CreatedAt: dated(), Kind: sealKind, Tags: [][]string{},
		Content: sealContent})
	if err != nil {
		return nostr.Event{}, fmt.Errorf("seal: %w", err)
	}
	sealJSON, _ := sealed.MarshalJSON()

	oneTime, err := m.oneTimeKey()
	if err != nil {
		return nostr.Event{}, fmt.Errorf("gift wrap: %w", err)
	}
	wrapContent, err := m.encrypt(ctx, oneTime, to, sealJSON, wrapNonce)
	if err != nil {
		return nostr.Event{}, fmt.Errorf("gift wrap: %w", err)
	}
	wrapped, err := oneTime.Sign(ctx, nostr.Event{CreatedAt: dated(), Kind: giftWrapKind, Tags: [][]string{{"p", to}},
		Content: wrapContent})
	if err != nil {
		return nostr.Event{}, fmt.Errorf("gift wrap: %w", err)
	}
	return wrapped, nil
}

// Unwrap opens a gift wrap made for the mailbox's key, as contract.Mailbox says, and returns the seal its sender signed
// and the rumor inside. It checks each layer before it reads the next, in this order, and returns the first problem it
// finds, naming the layer, never what the layer holds: ctx's error when it has ended; NotAGiftWrap for an event of
// another kind than 1059; contract.TooLarge for a wrap larger than Options.MaxOpened; contract.NotForThisKey for a
// wrap with no p tag, more than one, or one that names another key; nostr.WrongID or nostr.BadSignature for a wrap
// someone changed; seal's errors for a payload that doesn't open, such as seal.AuthenticationFailed; NotASeal for a
// wrap with no seal inside; WrongID or BadSignature for a seal someone changed; NotARumor for a seal with no rumor
// inside; and NotTheSender for a rumor whose author isn't the seal's signer.
func (m *Mailbox) Unwrap(ctx context.Context, wrap nostr.Event) (contract.Unwrapped, error) {
	if err := ctx.Err(); err != nil {
		return contract.Unwrapped{}, err
	}
	if wrap.Kind != giftWrapKind {
		return contract.Unwrapped{}, NotAGiftWrap
	}
	if size(wrap) > m.maxOpened {
		return contract.Unwrapped{}, contract.TooLarge
	}
	if to := wrap.TagValues("p"); len(to) != 1 || to[0] != m.PublicKey() {
		return contract.Unwrapped{}, contract.NotForThisKey
	}
	if err := wrap.Verify(); err != nil {
		return contract.Unwrapped{}, fmt.Errorf("gift wrap: %w", err)
	}
	sealJSON, err := m.decrypt(ctx, wrap.PubKey, wrap.Content)
	if err != nil {
		return contract.Unwrapped{}, fmt.Errorf("gift wrap: %w", err)
	}
	sealed, err := nostr.ParseEvent([]byte(sealJSON))
	if err != nil || sealed.Kind != sealKind || len(sealed.Tags) != 0 {
		return contract.Unwrapped{}, NotASeal
	}
	if err := sealed.Verify(); err != nil {
		return contract.Unwrapped{}, fmt.Errorf("seal: %w", err)
	}
	rumorJSON, err := m.decrypt(ctx, sealed.PubKey, sealed.Content)
	if err != nil {
		return contract.Unwrapped{}, fmt.Errorf("seal: %w", err)
	}
	rumor, err := nostr.ParseRumor([]byte(rumorJSON))
	if err != nil {
		return contract.Unwrapped{}, NotARumor
	}
	if rumor.PubKey != sealed.PubKey {
		return contract.Unwrapped{}, NotTheSender
	}
	return contract.Unwrapped{Seal: sealed, Rumor: rumor}, nil
}

// Seal seals data from the mailbox's key to the key to, as contract.Mailbox says: a NIP-44 version 2 payload, in
// base64, that to's holder opens with the conversation key it agrees with the mailbox's key. NIP-44 encrypts text, so
// data is UTF-8 of 1 to Options.MaxSealed bytes.
// It returns nostr.NotLowercaseHex for a to that isn't 64 lowercase hex digits, and seal.NotAPublicKey for one that
// isn't a key; contract.NothingToSeal for no data, contract.NotText for data that isn't UTF-8, and contract.TooLarge
// for more than Options.MaxSealed, each with seal's problem beside it; seal.NoRandomness when the reader can't give
// the nonce; the holder's error; and ctx's when it has ended.
func (m *Mailbox) Seal(ctx context.Context, data []byte, to string) (string, error) {
	if err := ctx.Err(); err != nil {
		return "", err
	}
	if err := checkKey(to); err != nil {
		return "", err
	}
	var nonce [32]byte
	if err := m.read(nonce[:]); err != nil {
		return "", err
	}
	return m.encrypt(ctx, m.holder, to, data, nonce)
}

// checkKey returns nostr.NotLowercaseHex for a to that isn't a public key as Nostr writes one, 64 lowercase hex
// digits, as contract's references check one.
func checkKey(to string) error {
	return contract.Ref{Type: contract.RefKey, Value: to}.Validate()
}

// size is a gift wrap's size as Options.MaxOpened counts it: its content's bytes, and its tags' as JSON writes them
// unescaped, each tag in its brackets and each value in its quotes, with a comma.
func size(wrap nostr.Event) int {
	total := len(wrap.Content)
	for _, tag := range wrap.Tags {
		total += len("[]")
		for _, value := range tag {
			total += len(value) + len(`"",`)
		}
	}
	return total
}

// encrypt encrypts text from holder's key to the key to under nonce, within Options.MaxSealed. It refuses text as
// refused names it.
func (m *Mailbox) encrypt(ctx context.Context, holder seal.KeyHolder, to string, text []byte,
	nonce [32]byte) (string, error) {
	key, err := holder.ConversationKey(ctx, to)
	if err != nil {
		return "", err
	}
	payload, err := key.WithLimits(seal.Limits{MaxEncrypted: m.maxSealed}).Encrypt(string(text),
		bytes.NewReader(nonce[:]))
	return payload, refused(err, text)
}

// refused is err, which encrypting text gave, with contract's problem for it before seal's, so a service branches on
// contract's whichever Mailbox it holds: contract.NothingToSeal for no text, contract.TooLarge for text longer than
// the mailbox seals, and contract.NotText for text that isn't UTF-8. Any other err, or nil, is as it is.
func refused(err error, text []byte) error {
	switch {
	case errors.Is(err, seal.PlaintextLength) && len(text) == 0:
		return fmt.Errorf("%w: %w", contract.NothingToSeal, err)
	case errors.Is(err, seal.PlaintextLength):
		return fmt.Errorf("%w: %w", contract.TooLarge, err)
	case errors.Is(err, seal.NotText):
		return fmt.Errorf("%w: %w", contract.NotText, err)
	}
	return err
}

// decrypt opens payload, which the key from sealed to the mailbox's key, within Options.MaxOpened.
func (m *Mailbox) decrypt(ctx context.Context, from, payload string) (string, error) {
	key, err := m.holder.ConversationKey(ctx, from)
	if err != nil {
		return "", err
	}
	return key.WithLimits(seal.Limits{MaxDecrypted: m.maxOpened}).Decrypt(payload)
}

// oneTimeKey makes the holder of a key for one wrap alone: the key from 32 bytes of the reader, and its signature's
// auxiliary randomness from 32 more. Bytes that are no key are read again, oneTimeKeyTries times at most.
func (m *Mailbox) oneTimeKey() (*seal.LocalHolder, error) {
	for range oneTimeKeyTries {
		var secret [32]byte
		aux := make([]byte, 32)
		if err := m.read(secret[:], aux); err != nil {
			return nil, err
		}
		text := hex.AppendEncode(make([]byte, 0, 2*len(secret)), secret[:])
		holder, err := seal.NewLocalHolder(text, bytes.NewReader(aux))
		clear(secret[:])
		clear(text)
		if err == nil {
			return holder, nil
		}
	}
	return nil, fmt.Errorf("%w: the reader gives no secret key", seal.NoRandomness)
}

// read fills each buffer from the reader in turn, one call at a time.
func (m *Mailbox) read(buffers ...[]byte) error {
	m.reading.Lock()
	defer m.reading.Unlock()
	for _, buffer := range buffers {
		if _, err := io.ReadFull(m.random, buffer); err != nil {
			return fmt.Errorf("%w: %w", seal.NoRandomness, err)
		}
	}
	return nil
}
