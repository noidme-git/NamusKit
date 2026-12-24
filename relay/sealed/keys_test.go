package sealed_test

import (
	"bytes"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/sealed"
)

// quotesNone fails the test when what, written with any of fmt's verbs that show a value, or any error it wraps,
// holds 8 bytes in a row of any of the secrets: as they are, in hex in either case, or as the numbers of the bytes.
func quotesNone(t *testing.T, label string, what any, secrets ...[]byte) {
	t.Helper()
	shown := renderings(what)
	for _, secret := range secrets {
		for start := 0; start+8 <= len(secret); start++ {
			piece := secret[start : start+8]
			forms := []string{string(piece), hex.EncodeToString(piece), strings.ToUpper(hex.EncodeToString(piece)),
				strings.Trim(fmt.Sprint(piece), "[]")}
			for _, form := range forms {
				for _, text := range shown {
					if strings.Contains(text, form) {
						t.Errorf("%s, printed, holds 8 bytes of a key in a row", label)
						return
					}
				}
			}
		}
	}
}

// renderings are what as fmt writes it with each verb that shows a value, and the same for every error it wraps.
func renderings(what any) []string {
	if what == nil {
		return nil
	}
	var shown []string
	for _, verb := range []string{"%v", "%+v", "%#v", "%s", "%q", "%x", "%X", "%d"} {
		shown = append(shown, fmt.Sprintf(verb, what))
	}
	switch err := what.(type) {
	case interface{ Unwrap() error }:
		shown = append(shown, renderings(err.Unwrap())...)
	case interface{ Unwrap() []error }:
		for _, wrapped := range err.Unwrap() {
			shown = append(shown, renderings(wrapped)...)
		}
	}
	return shown
}

// randomBytes is n random bytes.
func randomBytes(n int) []byte {
	raw := make([]byte, n)
	rand.Read(raw)
	return raw
}

func TestAKeyFileThatHoldsNoKeyIsRefusedWithoutQuotingIt(t *testing.T) {
	short, long, whole := randomBytes(31), randomBytes(33), randomBytes(32)
	// Two X25519 public keys of small order, 32 bytes as any key is, but nothing can be sealed to them: every
	// shared secret with one is zero.
	zero := make([]byte, 32)
	orderEight := mustDecodeHex(t, "e0eb7a7c3b41b8ae1656e3faf19fc46ada098deb9c32b1fd866205165f49b800")
	files := []struct {
		name       string
		text       []byte // the file's text; nil for no key at all
		raw        []byte // the key the text was made from, if any
		publicOnly bool   // a key only for a public half, which another key's 32 bytes may be
	}{
		{"no key", nil, nil, false},
		{"a key of 31 bytes", []byte(hex.EncodeToString(short) + "\n"), short, false},
		{"a key of 33 bytes", []byte(hex.EncodeToString(long) + "\n"), long, false},
		{"a key twice", []byte(hex.EncodeToString(whole) + hex.EncodeToString(whole) + "\n"), whole, false},
		{"64 letters that aren't hex digits", []byte(strings.Repeat("z", 64) + "\n"), nil, false},
		{"a key and a Windows line end", []byte(hex.EncodeToString(whole) + "\r\n"), whole, false},
		{"a key after 0x", []byte("0x" + hex.EncodeToString(whole) + "\n"), whole, false},
		{"a key's 32 bytes, not in hex", whole, whole, false},
		{"a low-order public key: zero", []byte(hex.EncodeToString(zero) + "\n"), zero, true},
		{"a low-order public key: a point of order 8", []byte(hex.EncodeToString(orderEight) + "\n"), orderEight, true},
	}
	record := aRecord(t)
	uses := []struct {
		name   string
		public bool // the key is a public half
		use    func(t *testing.T, key keyfile.Key) error
	}{
		{"the master key", false, func(t *testing.T, key keyfile.Key) error {
			o := newFixture(t).options()
			o.MasterKey = key
			_, err := sealed.Open(o)
			return err
		}},
		{"the evidence key", true, func(t *testing.T, key keyfile.Key) error {
			_, err := sealed.Open(withRecords(newFixture(t).options(), key))
			return err
		}},
		{"the evidence key's private half", false, func(t *testing.T, key keyfile.Key) error {
			got, err := sealed.OpenRecord(key, record)
			if got != nil {
				t.Errorf("OpenRecord gave %d bytes with its refusal; want none", len(got))
			}
			return err
		}},
	}
	for _, use := range uses {
		for _, file := range files {
			if file.publicOnly && !use.public {
				continue
			}
			t.Run(use.name+", "+file.name, func(t *testing.T) {
				var key keyfile.Key
				if file.text != nil {
					key = keyText(t, file.text)
				}
				err := use.use(t, key)
				if !errors.Is(err, sealed.ErrKey) {
					t.Fatalf("got %v; want ErrKey", err)
				}
				quotesNone(t, "the refusal", err, file.text, file.raw)
			})
		}
	}
}

// mustDecodeHex is the bytes text gives in hex, failing the test when it doesn't.
func mustDecodeHex(t *testing.T, text string) []byte {
	t.Helper()
	raw, err := hex.DecodeString(text)
	if err != nil {
		t.Fatal(err)
	}
	return raw
}

// aRecord is a record a store gave out, sealed to a new evidence key.
func aRecord(t *testing.T) sealed.Record {
	t.Helper()
	f := newFixture(t)
	_, public := evidenceKey(t)
	store := open(t, withRecords(f.options(), public))
	record, err := store.Record(put(t, store, registration, []byte("a key's profile event")), moderator, forOrder)
	if err != nil {
		t.Fatalf("Record: %v", err)
	}
	return record
}

func TestNoPrintOrRefusalCarriesAKeysBytes(t *testing.T) {
	f := newFixture(t)
	var masterRaw []byte
	f.master, masterRaw = keyFor(t)
	evidence := newEvidenceKey(t)
	private, public := keyHolding(t, evidence.Bytes()), keyHolding(t, evidence.PublicKey().Bytes())
	o := withRecords(f.options(), public)
	store := open(t, o)
	data := []byte("a key's profile event")
	record, err := store.Record(put(t, store, registration, data), moderator, forOrder)
	if err != nil {
		t.Fatalf("Record: %v", err)
	}
	other, otherRaw := keyFor(t)
	keys := [][]byte{masterRaw, evidence.Bytes(), evidence.PublicKey().Bytes(), otherRaw}

	quotesNone(t, "the options", o, keys...)
	quotesNone(t, "the store", store, keys...)
	quotesNone(t, "the record", record, keys...)

	store.Close()
	wrongMaster := o
	wrongMaster.MasterKey = other
	refusals := []struct {
		name string
		want error
		err  func() error
	}{
		{"Open with another master key", sealed.ErrMasterKey, func() error {
			_, err := sealed.Open(wrongMaster)
			return err
		}},
		{"OpenRecord with another key", sealed.ErrAuthentication, func() error {
			_, err := sealed.OpenRecord(other, record)
			return err
		}},
	}
	for _, refusal := range refusals {
		t.Run(refusal.name, func(t *testing.T) {
			err := refusal.err()
			if !errors.Is(err, refusal.want) {
				t.Fatalf("got %v; want %v", err, refusal.want)
			}
			quotesNone(t, "the refusal", err, keys...)
		})
	}
	if got, err := sealed.OpenRecord(private, record); err != nil || !bytes.Equal(got, data) {
		t.Errorf("OpenRecord with the evidence key = %q, %v; want %q", got, err, data)
	}
}
