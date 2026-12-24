package seal

import (
	"encoding/binary"
	"encoding/hex"
	"strings"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// NIP-19's bech32 forms: npub for a public key, and nevent and naddr for pointers to an event and to an address,
// with relays to find them on. A key file may hold an nsec, which NewLocalHolder reads; this package writes none,
// so nothing of the relay parts can print one. They're for people to read and paste: events and filters carry keys
// and IDs in hex.

// The problems NIP-19's forms meet.
const (
	// NotBech32 is text that isn't bech32 (BIP-173): longer than the 5,000 characters NIP-19 allows, in mixed case,
	// with no separator, with a character bech32 hasn't (any outside ASCII among them), or whose checksum doesn't
	// match.
	NotBech32 strict.Problem = "not bech32"
	// WrongForm is bech32 of another NIP-19 form than the one asked for, such as an nsec read as an npub.
	WrongForm strict.Problem = "another NIP-19 form"
	// BadPointer is an nevent or naddr whose entries don't make one: an entry cut short; no ID, author or kind where
	// the form needs one, or one given twice; an ID or author that isn't 32 bytes, a kind that isn't 4 or names none
	// of NIP-01's; a relay or d that isn't UTF-8 or is longer than an entry's 255 bytes; an address no event has; or,
	// to write, more entries than fit in the 5,000 characters NIP-19 allows.
	BadPointer strict.Problem = "not a NIP-19 pointer"
)

// NIP-19's numbers.
const (
	// bech32Characters are bech32's 32 characters, by their values.
	bech32Characters = "qpzry9x8gf2tvdw0s3jn54khce6mua7l"
	// longestBech32 is the most characters NIP-19 allows a form.
	longestBech32 = 5000
	// checksumLength is how many characters a bech32 checksum takes.
	checksumLength = 6
	// longestEntry is the most bytes an entry's value holds: its length is one byte.
	longestEntry = 255
	// The entries' types: the ID (nevent) or the d (naddr), a relay, the author and the kind.
	entrySpecial, entryRelay, entryAuthor, entryKind = 0, 1, 2, 3
	// largestKind is the largest of NIP-01's kinds.
	largestKind = 65535
)

// EventPointer is what an nevent carries: an event's ID and, to help find it, relays it may be on, its author and
// its kind.
type EventPointer struct {
	// ID is the event's ID, as 64 lowercase hex digits.
	ID string
	// Relays are relays the event may be on, in their order; nil when the pointer gives none.
	Relays []string
	// Author is the event's author's public key, as 64 lowercase hex digits, or "" when the pointer doesn't say.
	Author string
	// Kind is the event's kind, or nil when the pointer doesn't say.
	Kind *nostr.Kind
}

// AddressPointer is what an naddr carries: the address of a replaceable or addressable event, and relays it may be
// on.
type AddressPointer struct {
	// Address is the event's address: its kind, its author and, for an addressable kind, its d.
	Address nostr.Address
	// Relays are relays the event may be on, in their order; nil when the pointer gives none.
	Relays []string
}

// EncodeNPub is publicKey, as 64 lowercase hex digits, in its npub form. It returns NotAPublicKey for a key that
// isn't one.
func EncodeNPub(publicKey string) (string, error) {
	if _, _, err := liftX(publicKey); err != nil {
		return "", err
	}
	data, _ := hex.DecodeString(publicKey)
	return bech32Encode("npub", data), nil
}

// DecodeNPub is the public key an npub gives, as 64 lowercase hex digits, in either case. It returns NotBech32 for
// text that isn't bech32, WrongForm for another form, and NotAPublicKey for one that doesn't give a key.
func DecodeNPub(text string) (string, error) {
	data, err := bech32Decode(text, "npub")
	if err != nil {
		return "", err
	}
	publicKey := hex.EncodeToString(data)
	if _, _, err := liftX(publicKey); err != nil {
		return "", err
	}
	return publicKey, nil
}

// EncodeNEvent is pointer in its nevent form, its entries in the order of their types. It returns BadPointer for a
// pointer it can't write: see BadPointer.
func EncodeNEvent(pointer EventPointer) (string, error) {
	var entries entryWriter
	entries.hex(entrySpecial, pointer.ID)
	entries.relays(pointer.Relays)
	if pointer.Author != "" {
		entries.hex(entryAuthor, pointer.Author)
	}
	if pointer.Kind != nil {
		entries.kind(*pointer.Kind)
	}
	return entries.written("nevent")
}

// EncodeNAddr is pointer in its naddr form, its entries in the order of their types. It returns BadPointer for a
// pointer it can't write: see BadPointer.
func EncodeNAddr(pointer AddressPointer) (string, error) {
	if !isAddress(pointer.Address) {
		return "", BadPointer
	}
	var entries entryWriter
	entries.text(entrySpecial, pointer.Address.Identifier)
	entries.relays(pointer.Relays)
	entries.hex(entryAuthor, pointer.Address.PubKey)
	entries.kind(pointer.Address.Kind)
	return entries.written("naddr")
}

// DecodeNEvent is the pointer an nevent gives, in either case. It reads past entries of a type NIP-19 doesn't name,
// as NIP-19 says. It returns NotBech32 for text that isn't bech32, WrongForm for another form, and BadPointer for
// entries that don't make a pointer.
func DecodeNEvent(text string) (EventPointer, error) {
	entries, err := readEntries(text, "nevent")
	if err != nil {
		return EventPointer{}, err
	}
	var pointer EventPointer
	id, hasID := entries.one(entrySpecial)
	author, hasAuthor := entries.one(entryAuthor)
	kind, hasKind := entries.one(entryKind)
	if !hasID || len(id) != 32 || hasAuthor && len(author) != 32 {
		return EventPointer{}, BadPointer
	}
	pointer.ID = hex.EncodeToString(id)
	if hasAuthor {
		pointer.Author = hex.EncodeToString(author)
	}
	if hasKind {
		k, isKind := readKind(kind)
		if !isKind {
			return EventPointer{}, BadPointer
		}
		pointer.Kind = &k
	}
	if pointer.Relays, err = entries.relays(); err != nil || entries.refused {
		return EventPointer{}, BadPointer
	}
	return pointer, nil
}

// DecodeNAddr is the pointer an naddr gives, in either case, as DecodeNEvent reads an nevent, and returns
// BadPointer too for an address no event has.
func DecodeNAddr(text string) (AddressPointer, error) {
	entries, err := readEntries(text, "naddr")
	if err != nil {
		return AddressPointer{}, err
	}
	identifier, hasIdentifier := entries.one(entrySpecial)
	author, hasAuthor := entries.one(entryAuthor)
	kindBytes, hasKind := entries.one(entryKind)
	kind, isKind := readKind(kindBytes)
	if !hasIdentifier || !utf8.Valid(identifier) || !hasAuthor || len(author) != 32 || !hasKind || !isKind {
		return AddressPointer{}, BadPointer
	}
	pointer := AddressPointer{Address: nostr.Address{Kind: kind, PubKey: hex.EncodeToString(author),
		Identifier: string(identifier)}}
	if pointer.Relays, err = entries.relays(); err != nil || entries.refused || !isAddress(pointer.Address) {
		return AddressPointer{}, BadPointer
	}
	return pointer, nil
}

// isAddress reports whether an event can have address: whether package nostr reads its text back as it.
func isAddress(address nostr.Address) bool {
	read, err := nostr.ParseAddress(address.String())
	return err == nil && read == address
}

// readKind reads a kind's entry: 4 bytes, big-endian, naming one of NIP-01's kinds.
func readKind(value []byte) (nostr.Kind, bool) {
	if len(value) != 4 {
		return 0, false
	}
	number := binary.BigEndian.Uint32(value)
	return nostr.Kind(number), number <= largestKind
}

// entryWriter writes a pointer's entries, and notes a value it can't write.
type entryWriter struct {
	data    []byte
	refused bool
}

// add writes one entry, or notes that value is too long for one.
func (w *entryWriter) add(kind byte, value []byte) {
	if len(value) > longestEntry {
		w.refused = true
		return
	}
	w.data = append(append(w.data, kind, byte(len(value))), value...)
}

// hex writes an entry of 32 bytes given as 64 lowercase hex digits, or notes text that isn't.
func (w *entryWriter) hex(kind byte, text string) {
	if !isLowercaseHex(text, 64) {
		w.refused = true
		return
	}
	value, _ := hex.DecodeString(text)
	w.add(kind, value)
}

// text writes an entry of UTF-8 text, or notes text that isn't.
func (w *entryWriter) text(kind byte, text string) {
	if !utf8.ValidString(text) {
		w.refused = true
		return
	}
	w.add(kind, []byte(text))
}

// written is the entries in the form prefix names, or BadPointer for entries refused or too many for the 5,000
// characters bech32Decode reads, so a pointer is written only when it reads back.
func (w *entryWriter) written(prefix string) (string, error) {
	if w.refused {
		return "", BadPointer
	}
	text := bech32Encode(prefix, w.data)
	if len(text) > longestBech32 {
		return "", BadPointer
	}
	return text, nil
}

// relays writes an entry for each relay.
func (w *entryWriter) relays(relays []string) {
	for _, relay := range relays {
		w.text(entryRelay, relay)
	}
}

// kind writes a kind's entry, or notes a kind NIP-01 hasn't.
func (w *entryWriter) kind(k nostr.Kind) {
	if k < 0 || k > largestKind {
		w.refused = true
		return
	}
	w.add(entryKind, binary.BigEndian.AppendUint32(nil, uint32(k)))
}

// pointerEntries are a pointer's entries of the types NIP-19 names, by type, in their order.
type pointerEntries struct {
	byType  map[byte][][]byte
	refused bool
}

// readEntries decodes text as the form prefix names and reads its entries, past those of types NIP-19 doesn't name.
func readEntries(text, prefix string) (pointerEntries, error) {
	data, err := bech32Decode(text, prefix)
	if err != nil {
		return pointerEntries{}, err
	}
	read := pointerEntries{byType: map[byte][][]byte{}}
	for len(data) > 0 {
		if len(data) < 2 || len(data) < 2+int(data[1]) {
			return pointerEntries{}, BadPointer
		}
		kind, value := data[0], data[2:2+int(data[1])]
		if kind <= entryKind {
			read.byType[kind] = append(read.byType[kind], value)
		}
		data = data[2+len(value):]
	}
	return read, nil
}

// one is the entry of a type a pointer has at most one of, and whether it has it; given twice, the entries are
// refused.
func (e *pointerEntries) one(kind byte) ([]byte, bool) {
	values := e.byType[kind]
	if len(values) > 1 {
		e.refused = true
	}
	if len(values) == 0 {
		return nil, false
	}
	return values[0], true
}

// relays are the relays' entries as text, nil when there are none, or BadPointer for one that isn't UTF-8.
func (e *pointerEntries) relays() ([]string, error) {
	var relays []string
	for _, value := range e.byType[entryRelay] {
		if !utf8.Valid(value) {
			return nil, BadPointer
		}
		relays = append(relays, string(value))
	}
	return relays, nil
}

// bech32Encode is data in bech32 under prefix, with its checksum.
func bech32Encode(prefix string, data []byte) string {
	values, _ := regroup(data, 8, 5, true)
	values = append(values, bech32Checksum(prefix, values)...)
	var text strings.Builder
	text.Grow(len(prefix) + 1 + len(values))
	text.WriteString(prefix)
	text.WriteByte('1')
	for _, value := range values {
		text.WriteByte(bech32Characters[value])
	}
	return text.String()
}

// bech32Decode is the data of text, bech32 under prefix, in either case but not both. It returns NotBech32 for
// text that isn't bech32, and WrongForm for bech32 under another prefix. Every character must be ASCII's, 33 to 126,
// before case is looked at, as Unicode's case mappings take some others to ASCII: the Kelvin sign's small letter is k.
func bech32Decode(text, prefix string) ([]byte, error) {
	if len(text) > longestBech32 {
		return nil, NotBech32
	}
	for index := range len(text) {
		if c := text[index]; c < 33 || c > 126 {
			return nil, NotBech32
		}
	}
	lower := strings.ToLower(text)
	if text != lower && text != strings.ToUpper(text) {
		return nil, NotBech32
	}
	separator := strings.LastIndexByte(lower, '1')
	if separator < 1 || separator+1+checksumLength > len(lower) {
		return nil, NotBech32
	}
	readPrefix := lower[:separator]
	values := make([]byte, 0, len(lower)-separator-1)
	for index := separator + 1; index < len(lower); index++ {
		value := strings.IndexByte(bech32Characters, lower[index])
		if value < 0 {
			return nil, NotBech32
		}
		values = append(values, byte(value))
	}
	if bech32Polymod(append(expandPrefix(readPrefix), values...)) != 1 {
		return nil, NotBech32
	}
	if readPrefix != prefix {
		return nil, WrongForm
	}
	data, ok := regroup(values[:len(values)-checksumLength], 5, 8, false)
	if !ok {
		return nil, NotBech32
	}
	return data, nil
}

// expandPrefix is a prefix as bech32's checksum reads it: the high bits of each character, a zero, then the low bits.
func expandPrefix(prefix string) []byte {
	expanded := make([]byte, 0, 2*len(prefix)+1)
	for index := range len(prefix) {
		expanded = append(expanded, prefix[index]>>5)
	}
	expanded = append(expanded, 0)
	for index := range len(prefix) {
		expanded = append(expanded, prefix[index]&31)
	}
	return expanded
}

// bech32Polymod is BIP-173's checksum polynomial over values.
func bech32Polymod(values []byte) uint32 {
	generators := [5]uint32{0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3}
	check := uint32(1)
	for _, value := range values {
		top := check >> 25
		check = (check&0x1ffffff)<<5 ^ uint32(value)
		for index, generator := range generators {
			if top>>index&1 == 1 {
				check ^= generator
			}
		}
	}
	return check
}

// bech32Checksum is the six values of values' checksum under prefix.
func bech32Checksum(prefix string, values []byte) []byte {
	all := append(append(expandPrefix(prefix), values...), make([]byte, checksumLength)...)
	polymod := bech32Polymod(all) ^ 1
	checksum := make([]byte, checksumLength)
	for index := range checksum {
		checksum[index] = byte(polymod>>(5*(5-index))) & 31
	}
	return checksum
}

// regroup is data's bits in groups of to bits instead of from, the last group padded with zeros when pad is true;
// without padding it reports false when what's left over isn't fewer than from zero bits.
func regroup(data []byte, from, to uint, pad bool) ([]byte, bool) {
	var regrouped []byte
	accumulator, held := uint32(0), uint(0)
	mask := uint32(1)<<to - 1
	for _, value := range data {
		accumulator = accumulator<<from | uint32(value)
		held += from
		for held >= to {
			held -= to
			regrouped = append(regrouped, byte(accumulator>>held&mask))
		}
		accumulator &= uint32(1)<<held - 1
	}
	if pad {
		if held > 0 {
			regrouped = append(regrouped, byte(accumulator<<(to-held)&mask))
		}
		return regrouped, true
	}
	return regrouped, held < from && accumulator == 0
}
