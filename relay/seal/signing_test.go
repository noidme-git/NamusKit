package seal_test

import (
	"bytes"
	"encoding/csv"
	"encoding/hex"
	"errors"
	"os"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/seal"
)

// bip340Vector is one row of BIP-340's published vectors, which relay/nostr/testdata holds (see testdata/README.md).
type bip340Vector struct {
	index, comment                                      string
	secretKey, publicKey, auxiliary, message, signature []byte
}

// signingVectors reads BIP-340's vector file and keeps the rows with a secret key: the ones Sign is checked against.
func signingVectors(t *testing.T) []bip340Vector {
	t.Helper()
	file, err := os.Open("../nostr/testdata/bip340-test-vectors.csv")
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	rows, err := csv.NewReader(file).ReadAll()
	if err != nil {
		t.Fatal(err)
	}
	header := []string{"index", "secret key", "public key", "aux_rand", "message", "signature", "verification result",
		"comment"}
	if len(rows) != 20 || !slices.Equal(rows[0], header) {
		t.Fatalf("the file has %d rows and the header %q; want BIP-340's header and 19 vectors", len(rows), rows[0])
	}
	decode := func(text string) []byte {
		data, err := hex.DecodeString(text)
		if err != nil {
			t.Fatalf("hex %q: %v", text, err)
		}
		return data
	}
	var vectors []bip340Vector
	for _, row := range rows[1:] {
		if row[1] == "" {
			continue
		}
		vectors = append(vectors, bip340Vector{index: row[0], secretKey: decode(row[1]), publicKey: decode(row[2]),
			auxiliary: decode(row[3]), message: decode(row[4]), signature: decode(row[5]), comment: row[7]})
	}
	if len(vectors) != 8 {
		t.Fatalf("%d vectors have a secret key; BIP-340 publishes 8", len(vectors))
	}
	return vectors
}

// Every row with a secret key: the holder made from it gives the row's public key, and signs the row's message with
// the row's auxiliary randomness, read from the reader it was given, into the row's signature, byte for byte. The
// messages are of 0, 1, 17, 32 and 100 bytes.
func TestLocalHolderMeetsBIP340sSigningVectors(t *testing.T) {
	for _, vector := range signingVectors(t) {
		t.Run("vector "+vector.index, func(t *testing.T) {
			holder, err := seal.NewLocalHolder([]byte(hex.EncodeToString(vector.secretKey)),
				bytes.NewReader(vector.auxiliary))
			if err != nil {
				t.Fatalf("NewLocalHolder: %v", err)
			}
			if got, want := holder.PublicKey(), hex.EncodeToString(vector.publicKey); got != want {
				t.Errorf("PublicKey: got %s, want %s", got, want)
			}
			signature, err := seal.SignMessage(holder, vector.message)
			if err != nil || !bytes.Equal(signature, vector.signature) {
				t.Errorf("signature: got %x, %v; want %x (%s)", signature, err, vector.signature, vector.comment)
			}
		})
	}
}

// failingReader is randomness that has run out.
type failingReader struct{}

func (failingReader) Read([]byte) (int, error) {
	return 0, errors.New("no more randomness")
}

// Each signature reads its 32 bytes of auxiliary randomness afresh, and gives none when the reader can't.
func TestLocalHolderReadsAuxiliaryRandomnessForEachSignature(t *testing.T) {
	vector := signingVectors(t)[1]
	twice := append(slices.Clone(vector.auxiliary), vector.auxiliary...)
	holder, err := seal.NewLocalHolder([]byte(hex.EncodeToString(vector.secretKey)), bytes.NewReader(twice))
	if err != nil {
		t.Fatal(err)
	}
	for attempt := range 2 {
		signature, err := seal.SignMessage(holder, vector.message)
		if err != nil || !bytes.Equal(signature, vector.signature) {
			t.Errorf("signature %d: got %x, %v; want %x", attempt+1, signature, err, vector.signature)
		}
	}
	if signature, err := seal.SignMessage(holder, vector.message); !errors.Is(err, seal.NoRandomness) {
		t.Errorf("with the reader used up: got %x, %v; want NoRandomness", signature, err)
	}
	starved, err := seal.NewLocalHolder([]byte(hex.EncodeToString(vector.secretKey)), failingReader{})
	if err != nil {
		t.Fatal(err)
	}
	if signature, err := seal.SignMessage(starved, vector.message); !errors.Is(err, seal.NoRandomness) {
		t.Errorf("with a failing reader: got %x, %v; want NoRandomness", signature, err)
	}
}

// A key BIP-340 doesn't take is refused: 0, the curve's order and above, and text that isn't 64 hex digits. Spaces
// and a newline around the digits, as a key file may end, are read past.
func TestNewLocalHolderReadsAKeyFilesHex(t *testing.T) {
	const order = "fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141"
	vector := signingVectors(t)[0]
	digits := hex.EncodeToString(vector.secretKey)
	tests := []struct {
		name string
		key  string
		want error
	}{
		{"64 hex digits", digits, nil},
		{"with a newline after", digits + "\n", nil},
		{"with spaces around", "  " + digits + " \r\n", nil},
		{"in capitals", string(bytes.ToUpper([]byte(digits))), nil},
		{"0", "0000000000000000000000000000000000000000000000000000000000000000", seal.NotASecretKey},
		{"the order", order, seal.NotASecretKey},
		{"above the order", "fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364142", seal.NotASecretKey},
		{"a digit short", digits[1:], seal.NotASecretKey},
		{"a digit long", digits + "0", seal.NotASecretKey},
		{"not hex", "g" + digits[1:], seal.NotASecretKey},
		{"a space inside", digits[:32] + " " + digits[32:], seal.NotASecretKey},
		{"empty", "", seal.NotASecretKey},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			holder, err := seal.NewLocalHolder([]byte(test.key), bytes.NewReader(nil))
			if !errors.Is(err, test.want) {
				t.Fatalf("got %v, want %v", err, test.want)
			}
			if test.want == nil && holder.PublicKey() != hex.EncodeToString(vector.publicKey) {
				t.Errorf("PublicKey: got %s, want %x", holder.PublicKey(), vector.publicKey)
			}
			if test.want != nil && holder != nil {
				t.Errorf("a holder came with the refusal")
			}
		})
	}
}
