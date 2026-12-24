package bip340

import (
	"bytes"
	"encoding/csv"
	"encoding/hex"
	"os"
	"slices"
	"testing"
)

// bip340Vector is one row of BIP-340's published vectors (relay/nostr/testdata/README.md).
type bip340Vector struct {
	index, comment                                      string
	secretKey, publicKey, auxiliary, message, signature []byte
	verifies                                            bool
}

// readVectors reads BIP-340's vector file, checking its header and its count.
func readVectors(t *testing.T) []bip340Vector {
	t.Helper()
	file, err := os.Open("../../testdata/bip340-test-vectors.csv")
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
		vectors = append(vectors, bip340Vector{
			index: row[0], secretKey: decode(row[1]), publicKey: decode(row[2]), auxiliary: decode(row[3]),
			message: decode(row[4]), signature: decode(row[5]), verifies: row[6] == "TRUE", comment: row[7],
		})
	}
	return vectors
}

// Every row's verdict, over keys off the curve or past the field, signatures out of range, a challenge of 0, and
// messages of 0, 1, 17 and 100 bytes.
func TestVerifyMeetsBIP340sVectors(t *testing.T) {
	for _, vector := range readVectors(t) {
		t.Run("vector "+vector.index, func(t *testing.T) {
			if got := Verify(vector.publicKey, vector.message, vector.signature); got != vector.verifies {
				t.Errorf("Verify: got %v, want %v (%s)", got, vector.verifies, vector.comment)
			}
		})
	}
}

// Every row with a secret key: its public key, and its signature byte for byte from the same message and auxiliary
// randomness.
func TestSignMeetsBIP340sVectors(t *testing.T) {
	signed := 0
	for _, vector := range readVectors(t) {
		if len(vector.secretKey) == 0 {
			continue
		}
		signed++
		t.Run("vector "+vector.index, func(t *testing.T) {
			publicKey, err := PublicKey(vector.secretKey)
			if err != nil || !bytes.Equal(publicKey, vector.publicKey) {
				t.Errorf("PublicKey: got %x, %v; want %x", publicKey, err, vector.publicKey)
			}
			signature, err := Sign(vector.secretKey, vector.message, vector.auxiliary)
			if err != nil || !bytes.Equal(signature, vector.signature) {
				t.Errorf("Sign: got %x, %v; want %x (%s)", signature, err, vector.signature, vector.comment)
			}
		})
	}
	if signed != 8 {
		t.Errorf("%d vectors have a secret key; BIP-340 publishes 8", signed)
	}
}

// Keys and signatures of other lengths than BIP-340's are refused, not read in part.
func TestVerifyRefusesOtherLengths(t *testing.T) {
	vector := readVectors(t)[0]
	if !Verify(vector.publicKey, vector.message, vector.signature) {
		t.Fatal("BIP-340's vector 0 doesn't verify")
	}
	tests := []struct {
		name                 string
		publicKey, signature []byte
	}{
		{"a key a byte short", vector.publicKey[1:], vector.signature},
		{"a key a byte long", append([]byte{0}, vector.publicKey...), vector.signature},
		{"a signature a byte short", vector.publicKey, vector.signature[1:]},
		{"a signature a byte long", vector.publicKey, append(slices.Clone(vector.signature), 0)},
	}
	for _, test := range tests {
		if Verify(test.publicKey, vector.message, test.signature) {
			t.Errorf("%s: verified", test.name)
		}
	}
}

// A secret key BIP-340 doesn't take, and auxiliary randomness of another length, are refused.
func TestSignRefuses(t *testing.T) {
	order, _ := hex.DecodeString(groupOrder)
	one := append(make([]byte, 31), 1)
	tests := []struct {
		name                 string
		secretKey, auxiliary []byte
		want                 error
	}{
		{"a key of 0", make([]byte, 32), make([]byte, 32), NotASecretKey},
		{"a key equal to the order", order, make([]byte, 32), NotASecretKey},
		{"a key a byte short", one[1:], make([]byte, 32), NotASecretKey},
		{"auxiliary randomness a byte short", one, make([]byte, 31), NotAuxiliary},
	}
	for _, test := range tests {
		if _, err := Sign(test.secretKey, []byte("message"), test.auxiliary); err != test.want {
			t.Errorf("%s: Sign gave %v, want %v", test.name, err, test.want)
		}
	}
	if _, err := PublicKey(make([]byte, 32)); err != NotASecretKey {
		t.Errorf("PublicKey of 0: got %v, want NotASecretKey", err)
	}
}
