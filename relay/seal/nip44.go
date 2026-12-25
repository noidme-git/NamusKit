package seal

import (
	"crypto/hkdf"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"fmt"
	"io"
	"math"
	"math/bits"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/strict"
)

// The problems a ConversationKey finds.
const (
	// PlaintextLength is text to encrypt that is empty or longer than the key's MaxEncrypted, or a payload that holds,
	// or is too long to hold no more than, the key's MaxDecrypted.
	PlaintextLength strict.Problem = "text too short or too long"
	// NotText is text to encrypt, or text a payload holds, that isn't UTF-8.
	NotText strict.Problem = "not UTF-8 text"
	// UnknownVersion is a payload of another version than 2, or one that starts with "#", which NIP-44 keeps for
	// encodings other than base64.
	UnknownVersion strict.Problem = "unknown encryption version"
	// MalformedPayload is a payload too short to be one, or that isn't base64 in its standard alphabet with its
	// padding.
	MalformedPayload strict.Problem = "malformed payload"
	// AuthenticationFailed is a payload whose MAC isn't its own: one that was changed, or encrypted for another
	// conversation.
	AuthenticationFailed strict.Problem = "authentication failed"
	// BadPadding is a payload, authentic, whose text's length doesn't match its padding.
	BadPadding strict.Problem = "invalid padding"
	// NoConversationKey is the zero ConversationKey, which no holder made.
	NoConversationKey strict.Problem = "no conversation key"
)

// NIP-44 version 2's numbers.
const (
	// payloadVersion is the version byte a payload starts with.
	payloadVersion = 2
	// framing is the bytes a payload holds around its padded text: the version, the 32-byte nonce and the 32-byte
	// MAC.
	framing = 1 + 32 + 32
	// shortestPayload and shortestData are the fewest base64 characters, and bytes, a payload has: a padded text of
	// 32 bytes and its two-byte length, framed.
	shortestPayload, shortestData = 132, 99
	// longestShortLength is the longest text NIP-44's two-byte length carries. Longer text is written with two zero
	// bytes, then its length in four.
	longestShortLength = 1<<16 - 1
	// longestLength is the highest either limit can be: the longest text the six-byte length carries, or, where an
	// int has 32 bits, a quarter of the largest int, so a payload's padded and base64 lengths still fit in one.
	longestLength = min(1<<32-1, math.MaxInt/4)
	// defaultMaxEncrypted and defaultMaxDecrypted are Limits' defaults.
	defaultMaxEncrypted, defaultMaxDecrypted = longestShortLength, 1 << 20
)

// Limits are how long a text a ConversationKey encrypts and decrypts may be, in bytes of UTF-8. NIP-44 leaves each
// implementation its own maximum; these are the ones of the Swift kits' ConversationKey.Limits, so the two read
// each other's payloads. A zero field takes its default, and none goes past 4,294,967,295 bytes, the most the six-byte
// length carries, or 536,870,911 bytes where an int has 32 bits.
type Limits struct {
	// MaxEncrypted is the longest text Encrypt takes: 65,535 bytes by default, which every NIP-44 version 2 reader
	// decrypts. Longer text is written with the six-byte length, which readers written before it can't decrypt.
	MaxEncrypted int
	// MaxDecrypted is the longest text Decrypt gives: 1 MiB by default. A payload too long to hold no more is refused
	// before it's decoded, so a large one costs little to refuse.
	MaxDecrypted int
}

// within is a limit, its default when it's 0 or below, and never above longestLength.
func within(limit, fallback int) int {
	if limit <= 0 {
		return fallback
	}
	return min(limit, longestLength)
}

// ConversationKey is the key two secp256k1 keys share for NIP-44 version 2: a KeyHolder agrees it from its own
// secret key and the other's public key, and the other side agrees the same key from theirs. It encrypts text into
// payloads, base64 text as events carry them, and decrypts payloads back. Encrypting pads the text so its length says
// little, encrypts it with ChaCha20 under keys derived from the conversation key and a random nonce, and
// authenticates it with HMAC-SHA256.
//
// NIP-44 hides what's said, not who says it to whom, nor when; gift wraps hide those too. A ConversationKey never
// prints its key: fmt gives "seal.ConversationKey(redacted)" with every verb, also inside a struct that holds it.
type ConversationKey struct {
	// key gives the key's bytes. It's a function, so no reflection reaches them; nil for the zero ConversationKey.
	key    func() [32]byte
	limits Limits
}

// newConversationKey is the conversation key of the 32 bytes key, within the default limits.
func newConversationKey(key [32]byte) ConversationKey {
	return ConversationKey{key: func() [32]byte { return key }}
}

// WithLimits is the same key within limits.
func (k ConversationKey) WithLimits(limits Limits) ConversationKey {
	k.limits = limits
	return k
}

// Format writes "seal.ConversationKey(redacted)" whatever the verb, so the key's bytes never print through fmt.
func (k ConversationKey) Format(f fmt.State, verb rune) {
	io.WriteString(f, "seal.ConversationKey(redacted)")
}

// messageKeys are the keys one payload is encrypted with.
type messageKeys struct {
	chachaKey   [32]byte
	chachaNonce [12]byte
	hmacKey     [32]byte
}

// messageKeys derives one payload's keys: HKDF-SHA256 expanded from the conversation key, with the payload's nonce as
// its info, to 76 bytes, cut into ChaCha20's key and nonce and HMAC-SHA256's key.
func (k ConversationKey) messageKeys(nonce [32]byte) messageKeys {
	key := k.key()
	defer clear(key[:])
	expanded, _ := hkdf.Expand(sha256.New, key[:], string(nonce[:]), 76)
	defer clear(expanded)
	var keys messageKeys
	copy(keys.chachaKey[:], expanded[:32])
	copy(keys.chachaNonce[:], expanded[32:44])
	copy(keys.hmacKey[:], expanded[44:])
	return keys
}

// wipe zeroes the keys.
func (m *messageKeys) wipe() {
	clear(m.chachaKey[:])
	clear(m.chachaNonce[:])
	clear(m.hmacKey[:])
}

// mac is HMAC-SHA256 of the nonce, then the ciphertext, with the payload's HMAC key.
func (m *messageKeys) mac(nonce, ciphertext []byte) []byte {
	code := hmac.New(sha256.New, m.hmacKey[:])
	code.Write(nonce)
	code.Write(ciphertext)
	return code.Sum(nil)
}

// paddedLength is the length of length bytes of text, padded: at least 32, then in steps that grow with the length,
// an eighth of the next power of two beyond 256.
func paddedLength(length int) int {
	if length <= 32 {
		return 32
	}
	nextPower := 1 << bits.Len(uint(length-1))
	chunk := 32
	if nextPower > 256 {
		chunk = nextPower / 8
	}
	return chunk * ((length-1)/chunk + 1)
}

// lengthPrefix is how many bytes a text's length takes before it: two, or six past 65,535 bytes.
func lengthPrefix(length int) int {
	if length > longestShortLength {
		return 6
	}
	return 2
}

// padded is text with its length before it, then zeros to its padded length.
func padded(text string) []byte {
	prefix := lengthPrefix(len(text))
	padded := make([]byte, prefix+paddedLength(len(text)))
	if prefix == 2 {
		binary.BigEndian.PutUint16(padded, uint16(len(text)))
	} else {
		binary.BigEndian.PutUint32(padded[2:], uint32(len(text)))
	}
	copy(padded[prefix:], text)
	return padded
}

// Encrypt is text encrypted for this conversation, with a nonce of 32 bytes read from random, as a NIP-44 version 2
// payload. It returns PlaintextLength for text that is empty or longer than the key's MaxEncrypted, NotText for text
// that isn't UTF-8, NoRandomness when random is nil or can't give the nonce, and NoConversationKey for the zero key.
// Never reuse a nonce with one key: random is crypto/rand's Reader in a command, a fixed reader in a test.
func (k ConversationKey) Encrypt(text string, random io.Reader) (string, error) {
	switch {
	case k.key == nil:
		return "", NoConversationKey
	case len(text) == 0 || len(text) > within(k.limits.MaxEncrypted, defaultMaxEncrypted):
		return "", PlaintextLength
	case !utf8.ValidString(text):
		return "", NotText
	case random == nil:
		return "", NoRandomness
	}
	var nonce [32]byte
	if _, err := io.ReadFull(random, nonce[:]); err != nil {
		return "", fmt.Errorf("%w: %w", NoRandomness, err)
	}
	keys := k.messageKeys(nonce)
	defer keys.wipe()
	payload := make([]byte, 0, framing+lengthPrefix(len(text))+paddedLength(len(text)))
	payload = append(append(payload, payloadVersion), nonce[:]...)
	ciphertext := padded(text)
	chacha20(&keys.chachaKey, &keys.chachaNonce, ciphertext)
	payload = append(payload, ciphertext...)
	payload = append(payload, keys.mac(nonce[:], ciphertext)...)
	return base64.StdEncoding.EncodeToString(payload), nil
}

// Decrypt is the text a NIP-44 version 2 payload encrypted for this conversation holds. It returns UnknownVersion
// for a payload of another version; PlaintextLength for one too long to hold no more than the key's MaxDecrypted,
// before decoding it, or that holds more; MalformedPayload for one too short or not base64; AuthenticationFailed
// for one that was changed or encrypted for another conversation, which it checks in constant time before it
// decrypts anything; BadPadding for one whose text's length doesn't match its padding; NotText for one whose text
// isn't UTF-8; and NoConversationKey for the zero key.
func (k ConversationKey) Decrypt(payload string) (string, error) {
	maxDecrypted := within(k.limits.MaxDecrypted, defaultMaxDecrypted)
	longestData := framing + lengthPrefix(maxDecrypted) + paddedLength(maxDecrypted)
	switch {
	case k.key == nil:
		return "", NoConversationKey
	case len(payload) > 0 && payload[0] == '#':
		return "", UnknownVersion
	case len(payload) > base64.StdEncoding.EncodedLen(longestData):
		return "", PlaintextLength
	case len(payload) < shortestPayload:
		return "", MalformedPayload
	}
	data, err := base64.StdEncoding.Strict().DecodeString(payload)
	switch {
	case err != nil || len(data) < shortestData:
		return "", MalformedPayload
	case len(data) > longestData:
		return "", PlaintextLength
	case data[0] != payloadVersion:
		return "", UnknownVersion
	}
	nonce := [32]byte(data[1:33])
	ciphertext, mac := data[33:len(data)-32], data[len(data)-32:]
	keys := k.messageKeys(nonce)
	defer keys.wipe()
	if !hmac.Equal(keys.mac(nonce[:], ciphertext), mac) {
		return "", AuthenticationFailed
	}
	chacha20(&keys.chachaKey, &keys.chachaNonce, ciphertext)
	text, err := unpadded(ciphertext, maxDecrypted)
	if err != nil {
		return "", err
	}
	if !utf8.Valid(text) {
		return "", NotText
	}
	return string(text), nil
}

// unpadded is the text in decrypted padding, at least 34 bytes: after its length, two bytes, or two zero bytes then
// four for a length past 65,535; the padding must be that length's. It returns BadPadding for padding that isn't, and
// PlaintextLength for text longer than maxDecrypted.
func unpadded(padded []byte, maxDecrypted int) ([]byte, error) {
	prefix, read := 2, uint64(binary.BigEndian.Uint16(padded))
	if read == 0 {
		prefix, read = 6, uint64(binary.BigEndian.Uint32(padded[2:]))
		if read <= longestShortLength {
			return nil, BadPadding
		}
	}
	// A length past the padding's can't be its own; refusing it first keeps it within an int on every platform.
	if read > uint64(len(padded)) {
		return nil, BadPadding
	}
	length := int(read)
	if len(padded) != prefix+paddedLength(length) {
		return nil, BadPadding
	}
	if length > maxDecrypted {
		return nil, PlaintextLength
	}
	return padded[prefix : prefix+length], nil
}
