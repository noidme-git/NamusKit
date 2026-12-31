package pushenv_test

import (
	"bytes"
	"crypto/ecdh"
	"encoding/hex"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/pushenv"
	"github.com/noidme-git/NamusKit/relay/pushenv/pushenvtest"
	"github.com/noidme-git/NamusKit/relay/vectors"
)

// pushEnvelopeInput is what goes into a case of the kit's push-envelope area: the relay's key, by its ID and its
// X25519 private key; the format's labels; the ephemeral key the kit pinned to seal the request, which crypto/hpke
// draws afresh for every seal here; the request's ID and JSON; and the answer's JSON, with the nonce it's sealed
// under. Bytes are lowercase hex, the labels too; the JSON is text. Every key and label is the kit's tests' own.
type pushEnvelopeInput struct {
	Answer              string `json:"answer"`
	AnswerLabel         string `json:"answerLabel"`
	AnswerNonce         string `json:"answerNonce"`
	EphemeralPrivateKey string `json:"ephemeralPrivateKey"`
	Request             string `json:"request"`
	RequestID           string `json:"requestID"`
	RequestLabel        string `json:"requestLabel"`
	ServerKeyID         byte   `json:"serverKeyID"`
	ServerPrivateKey    string `json:"serverPrivateKey"`
}

// pushEnvelopeExpect is what the format makes of a case: the request as the kit sealed it, the key its answer is
// sealed with, and the answer sealed under that key.
type pushEnvelopeExpect struct {
	AnswerKey    string `json:"answerKey"`
	Envelope     string `json:"envelope"`
	SealedAnswer string `json:"sealedAnswer"`
}

// anyLength is decoded's length for bytes of any length but none, such as a label's.
const anyLength = -1

// decoded is text in lowercase hex as bytes, of the length given, failing the test when it isn't.
func decoded(t *testing.T, text string, length int) []byte {
	t.Helper()
	data, err := hex.DecodeString(text)
	if err != nil || text != strings.ToLower(text) || len(data) == 0 || length != anyLength && len(data) != length {
		t.Fatalf("%.20q… isn't %d bytes in lowercase hex", text, length)
	}
	return data
}

// The kit seals requests in the format pushenv seals them in, and opens the answers pushenv opens. The relay's side
// of the format opens each case's request with the case's own server key and labels, to its request, under its key
// ID, with its answer key; the request's encapsulated key is the public half of the ephemeral key the kit pinned. The
// relay's side seals the case's answer under that key and the case's nonce to the kit's bytes, and pushenv opens them,
// as the request's sender, to the answer. pushenv seals the case's request to the same key under the same labels, and
// the relay's side opens that too, and seals an answer pushenv opens: its encapsulated key is fresh, as crypto/hpke
// draws it, so its bytes aren't the kit's. The kit has written the area, so a run without it fails.
func TestPushEnvelopeVectors(t *testing.T) {
	vectors.Require(t, "push-envelope").Run(t, func(t *testing.T, c vectors.Case) {
		var input pushEnvelopeInput
		var expect pushEnvelopeExpect
		c.Decode(t, &input, &expect)
		labels := pushenv.Labels{Request: decoded(t, input.RequestLabel, anyLength),
			Answer: decoded(t, input.AnswerLabel, anyLength)}
		private, err := ecdh.X25519().NewPrivateKey(decoded(t, input.ServerPrivateKey, 32))
		if err != nil {
			t.Fatal(err)
		}
		key := pushenvtest.Key{ID: input.ServerKeyID, Private: private}
		relay := pushenvtest.NewRelay(labels, key)
		id := pushenv.RequestID(decoded(t, input.RequestID, 16))
		nonce := decoded(t, input.AnswerNonce, 12)

		envelope := decoded(t, expect.Envelope, pushenv.RequestSize)
		request, err := relay.Open(envelope)
		if err != nil {
			t.Fatalf("the relay's side doesn't open the kit's request: %v", err)
		}
		if request.KeyID != input.ServerKeyID || string(request.JSON) != input.Request {
			t.Errorf("the kit's request opened to key %d and %q; want key %d and the case's request", request.KeyID,
				request.JSON, input.ServerKeyID)
		}
		if hex.EncodeToString(request.AnswerKey[:]) != expect.AnswerKey {
			t.Errorf("the kit's request gives the answer key %x; want %s", request.AnswerKey, expect.AnswerKey)
		}
		ephemeral, err := ecdh.X25519().NewPrivateKey(decoded(t, input.EphemeralPrivateKey, 32))
		if err != nil {
			t.Fatal(err)
		}
		if encapsulated := envelope[2:34]; !bytes.Equal(encapsulated, ephemeral.PublicKey().Bytes()) {
			t.Errorf("the request's encapsulated key, after its version and key ID, is %x; want the pinned key's "+
				"public half, %x", encapsulated, ephemeral.PublicKey().Bytes())
		}
		answer, err := request.SealAnswer([]byte(input.Answer), id, bytes.NewReader(nonce))
		if err != nil {
			t.Fatal(err)
		}
		if hex.EncodeToString(answer) != expect.SealedAnswer {
			t.Error("the relay's side sealed the case's answer to other bytes than the kit's")
		}
		answerKey := [32]byte(decoded(t, expect.AnswerKey, 32))
		opened, err := pushenv.SealedFor(id, answerKey).OpenAnswer(decoded(t, expect.SealedAnswer, pushenv.AnswerSize))
		if err != nil || string(opened) != input.Answer {
			t.Errorf("the kit's sealed answer opened to %q, %v; want the case's answer", opened, err)
		}

		sender, err := pushenv.New(labels)
		if err != nil {
			t.Fatal(err)
		}
		sealed, err := sender.Seal([]byte(input.Request), id, key.ServerKey())
		if err != nil {
			t.Fatal(err)
		}
		own, err := relay.Open(sealed.Body)
		if err != nil || own.KeyID != input.ServerKeyID || string(own.JSON) != input.Request {
			t.Fatalf("the request pushenv sealed opened to key %d and %q, %v; want key %d and the case's request",
				own.KeyID, own.JSON, err, input.ServerKeyID)
		}
		ownAnswer, err := own.SealAnswer([]byte(input.Answer), id, bytes.NewReader(nonce))
		if err != nil {
			t.Fatal(err)
		}
		if opened, err := sealed.OpenAnswer(ownAnswer); err != nil || string(opened) != input.Answer {
			t.Errorf("the answer to the request pushenv sealed opened to %q, %v; want the case's answer", opened, err)
		}
	})
}
