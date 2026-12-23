package nostr

import (
	"encoding/csv"
	"encoding/hex"
	"os"
	"slices"
	"testing"
)

// BIP-340's published vectors (testdata/README.md): every row's verdict, over keys off the curve or past the field,
// signatures out of range, a challenge of 0, and messages of 0, 1, 17 and 100 bytes.
func TestVerifySchnorrMeetsBIP340sVectors(t *testing.T) {
	file, err := os.Open("testdata/bip340-test-vectors.csv")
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
	decode := func(t *testing.T, text string) []byte {
		t.Helper()
		data, err := hex.DecodeString(text)
		if err != nil {
			t.Fatalf("hex %q: %v", text, err)
		}
		return data
	}
	for _, row := range rows[1:] {
		t.Run("vector "+row[0], func(t *testing.T) {
			publicKey, message, signature := decode(t, row[2]), decode(t, row[4]), decode(t, row[5])
			want := row[6] == "TRUE"
			if got := verifySchnorr(publicKey, message, signature); got != want {
				t.Errorf("verifySchnorr: got %v, want %v (%s)", got, want, row[7])
			}
		})
	}
}

// Keys and signatures of other lengths than BIP-340's are refused, not read in part.
func TestVerifySchnorrRefusesOtherLengths(t *testing.T) {
	publicKey, _ := hex.DecodeString("F9308A019258C31049344F85F89D5229B531C845836F99B08601F113BCE036F9")
	signature, _ := hex.DecodeString("E907831F80848D1069A5371B402410364BDF1C5F8307B0084C55F1CE2DCA8215" +
		"25F66A4A85EA8B71E482A74F382D2CE5EBEEE8FDB2172F477DF4900D310536C0")
	message := make([]byte, 32)
	if !verifySchnorr(publicKey, message, signature) {
		t.Fatal("BIP-340's vector 0 doesn't verify")
	}
	tests := []struct {
		name                 string
		publicKey, signature []byte
	}{
		{"a key a byte short", publicKey[1:], signature},
		{"a key a byte long", append([]byte{0}, publicKey...), signature},
		{"a signature a byte short", publicKey, signature[1:]},
		{"a signature a byte long", publicKey, append(slices.Clone(signature), 0)},
	}
	for _, test := range tests {
		if verifySchnorr(test.publicKey, message, test.signature) {
			t.Errorf("%s: verified", test.name)
		}
	}
}
