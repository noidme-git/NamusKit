package pushenv_test

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"encoding/binary"
	"errors"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/pushenv"
	"github.com/noidme-git/NamusKit/relay/pushenv/pushenvtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// labels are the tests' labels: no relay uses them.
func labels() pushenv.Labels {
	return pushenv.Labels{Request: []byte("test-push/v1/req"), Answer: []byte("test-push/v1/resp")}
}

// newEnvelope makes an envelope with the tests' labels, failing the test if it can't.
func newEnvelope(t *testing.T) pushenv.Envelope {
	t.Helper()
	envelope, err := pushenv.New(labels())
	if err != nil {
		t.Fatal(err)
	}
	return envelope
}

// requestID is a test request ID: 16 bytes of n.
func requestID(n byte) pushenv.RequestID {
	return pushenv.RequestID(bytes.Repeat([]byte{n}, 16))
}

// sealed seals json to key with the tests' labels under requestID(1), failing the test if it can't.
func sealed(t *testing.T, json []byte, key pushenvtest.Key) pushenv.Sealed {
	t.Helper()
	s, err := newEnvelope(t).Seal(json, requestID(1), key.ServerKey())
	if err != nil {
		t.Fatal(err)
	}
	return s
}

func TestSealOpensAtTheRelay(t *testing.T) {
	first, second := pushenvtest.NewKey(1, "first"), pushenvtest.NewKey(2, "second")
	last := pushenvtest.NewKey(255, "last")
	relay := pushenvtest.NewRelay(labels(), first, second, last)
	tests := []struct {
		name string
		json string
		key  pushenvtest.Key
	}{
		{"a short request", `{"op":"hello"}`, first},
		{"to the relay's next key", `{"op":"hello"}`, second},
		{"to the highest key ID", `{"op":"hello"}`, last},
		{"no JSON at all", ``, first},
		{"UTF-8 text", `{"op":"note","text":"चाय ☕ café"}`, first},
		{"the longest request", `{"fill":"` + strings.Repeat("a", pushenv.MaxRequestJSON-11) + `"}`, first},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			s := sealed(t, []byte(test.json), test.key)
			if len(s.Body) != pushenv.RequestSize {
				t.Fatalf("the body is %d bytes, want %d", len(s.Body), pushenv.RequestSize)
			}
			if s.Body[0] != 1 || s.Body[1] != test.key.ID {
				t.Errorf("the body starts %d, %d; want the version, 1, and the key ID, %d", s.Body[0], s.Body[1],
					test.key.ID)
			}
			if s.ID != requestID(1) {
				t.Errorf("the sealed request's ID is %x, want %x", s.ID, requestID(1))
			}
			request, err := relay.Open(s.Body)
			if err != nil {
				t.Fatal(err)
			}
			if request.KeyID != test.key.ID || string(request.JSON) != test.json {
				t.Errorf("the relay opened key %d and %q, want key %d and %q", request.KeyID, request.JSON,
					test.key.ID, test.json)
			}
		})
	}
}

func TestEachSealIsFresh(t *testing.T) {
	key := pushenvtest.NewKey(1, "first")
	a, b := sealed(t, []byte(`{"op":"hello"}`), key), sealed(t, []byte(`{"op":"hello"}`), key)
	if bytes.Equal(a.Body, b.Body) {
		t.Error("two seals of one request are the same bytes, want a fresh encapsulated key each time")
	}
}

func TestSealRefuses(t *testing.T) {
	key := pushenvtest.NewKey(1, "first")
	tooLong := []byte(`{"fill":"` + strings.Repeat("a", pushenv.MaxRequestJSON-10) + `"}`)
	if _, err := newEnvelope(t).Seal(tooLong, requestID(1), key.ServerKey()); !errors.Is(err, pushenv.ErrTooLarge) {
		t.Errorf("a request a byte too long: got %v, want ErrTooLarge", err)
	}
	lowOrder := pushenv.ServerKey{ID: 1} // all zeros, a point of low order, with which X25519 agrees no secret
	if _, err := newEnvelope(t).Seal([]byte(`{}`), requestID(1), lowOrder); !errors.Is(err, pushenv.ErrServerKey) {
		t.Errorf("a key of low order: got %v, want ErrServerKey", err)
	}
}

func TestNewTakesEveryLabelFromItsCaller(t *testing.T) {
	for _, l := range []pushenv.Labels{
		{},
		{Request: []byte("test-push/v1/req")},
		{Answer: []byte("test-push/v1/resp")},
		{Request: []byte{}, Answer: []byte("test-push/v1/resp")},
	} {
		if _, err := pushenv.New(l); !errors.Is(err, pushenv.ErrLabels) {
			t.Errorf("New(%q, %q) returned %v, want ErrLabels", l.Request, l.Answer, err)
		}
	}
	given := labels()
	envelope, err := pushenv.New(given)
	if err != nil {
		t.Fatal(err)
	}
	given.Request[0] = 'X' // a caller's later change to its labels changes nothing the envelope seals
	key := pushenvtest.NewKey(1, "first")
	s, err := envelope.Seal([]byte(`{}`), requestID(1), key.ServerKey())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := pushenvtest.NewRelay(labels(), key).Open(s.Body); err != nil {
		t.Errorf("the relay with the labels as given didn't open the request: %v", err)
	}
}

func TestARequestIsBoundToItsLabelsAndKey(t *testing.T) {
	key := pushenvtest.NewKey(1, "first")
	s := sealed(t, []byte(`{"op":"hello"}`), key)
	other := labels()
	other.Request = []byte("test-push/v2/req")
	relays := []struct {
		name  string
		relay *pushenvtest.Relay
	}{
		{"another request label", pushenvtest.NewRelay(other, key)},
		{"another key under the same ID", pushenvtest.NewRelay(labels(), pushenvtest.NewKey(1, "another"))},
		{"no key of the request's ID", pushenvtest.NewRelay(labels(), pushenvtest.NewKey(2, "first"))},
	}
	for _, r := range relays {
		if _, err := r.relay.Open(s.Body); err == nil {
			t.Errorf("%s: the relay opened the request", r.name)
		}
	}
	changed := bytes.Clone(s.Body)
	changed[1] = 2 // the key ID is the associated data: a relay that reads another can't open it
	if _, err := pushenvtest.NewRelay(labels(), key, pushenvtest.NewKey(2, "first")).Open(changed); err == nil {
		t.Error("the relay opened a request whose key ID changed on the way")
	}
}

// sealByHand seals plaintext as a relay seals an answer, written from the format and not from package pushenvtest:
// a nonce of 12 bytes, then AES-256-GCM's ciphertext and tag, under key, with id as the associated data.
func sealByHand(t *testing.T, plaintext []byte, key [32]byte, id pushenv.RequestID) []byte {
	t.Helper()
	block, err := aes.NewCipher(key[:])
	if err != nil {
		t.Fatal(err)
	}
	aead, err := cipher.NewGCM(block)
	if err != nil {
		t.Fatal(err)
	}
	nonce := bytes.Repeat([]byte{9}, aead.NonceSize())
	return aead.Seal(nonce, nonce, plaintext, id[:])
}

// padded is json as an answer carries it: its length in two bytes, big-endian, then json, then zeros to 228 bytes.
func padded(json string) []byte {
	plaintext := binary.BigEndian.AppendUint16(nil, uint16(len(json)))
	plaintext = append(plaintext, json...)
	return append(plaintext, make([]byte, 228-len(plaintext))...)
}

func TestOpenAnswer(t *testing.T) {
	key := pushenvtest.NewKey(1, "first")
	relay := pushenvtest.NewRelay(labels(), key)
	s := sealed(t, []byte(`{"op":"hello"}`), key)
	request, err := relay.Open(s.Body)
	if err != nil {
		t.Fatal(err)
	}
	longest := `{"fill":"` + strings.Repeat("a", pushenv.MaxAnswerJSON-11) + `"}`
	tests := []struct {
		name   string
		answer []byte
		want   string
		err    error
	}{
		{"an answer", sealByHand(t, padded(`{"result":"ok"}`), request.AnswerKey, s.ID), `{"result":"ok"}`, nil},
		{"the longest answer", sealByHand(t, padded(longest), request.AnswerKey, s.ID), longest, nil},
		{"an empty answer", sealByHand(t, padded(``), request.AnswerKey, s.ID), ``, nil},
		{"a byte short", sealByHand(t, padded(`{}`)[:227], request.AnswerKey, s.ID), "", pushenv.ErrAnswer},
		{"a byte long", sealByHand(t, append(padded(`{}`), 0), request.AnswerKey, s.ID), "", pushenv.ErrAnswer},
		{"for another request", sealByHand(t, padded(`{}`), request.AnswerKey, requestID(2)), "", pushenv.ErrAnswer},
		{"under another key", sealByHand(t, padded(`{}`), [32]byte{1}, s.ID), "", pushenv.ErrAnswer},
		{"changed on the way", func() []byte {
			answer := sealByHand(t, padded(`{}`), request.AnswerKey, s.ID)
			answer[20] ^= 1
			return answer
		}(), "", pushenv.ErrAnswer},
		{"padded with more than zeros", func() []byte {
			plaintext := padded(`{}`)
			plaintext[227] = 1
			return sealByHand(t, plaintext, request.AnswerKey, s.ID)
		}(), "", pushenv.ErrAnswer},
		{"a length past its end", func() []byte {
			plaintext := padded(`{}`)
			binary.BigEndian.PutUint16(plaintext, 227)
			return sealByHand(t, plaintext, request.AnswerKey, s.ID)
		}(), "", pushenv.ErrAnswer},
		{"nothing", nil, "", pushenv.ErrAnswer},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			got, err := s.OpenAnswer(test.answer)
			if !errors.Is(err, test.err) || string(got) != test.want {
				t.Errorf("got %q, %v; want %q, %v", got, err, test.want, test.err)
			}
		})
	}
}

func TestAnAnswerIsBoundToItsLabel(t *testing.T) {
	key := pushenvtest.NewKey(1, "first")
	other := labels()
	other.Answer = []byte("test-push/v2/resp")
	s := sealed(t, []byte(`{"op":"hello"}`), key)
	request, err := pushenvtest.NewRelay(other, key).Open(s.Body)
	if err != nil {
		t.Fatal(err)
	}
	answer, err := request.SealAnswer([]byte(`{"result":"ok"}`), s.ID, testkit.Random("nonce"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := s.OpenAnswer(answer); !errors.Is(err, pushenv.ErrAnswer) {
		t.Errorf("an answer under another answer label: got %v, want ErrAnswer", err)
	}
}

func TestTheRelaysAnswerOpens(t *testing.T) {
	key := pushenvtest.NewKey(1, "first")
	s := sealed(t, []byte(`{"op":"hello"}`), key)
	request, err := pushenvtest.NewRelay(labels(), key).Open(s.Body)
	if err != nil {
		t.Fatal(err)
	}
	answer, err := request.SealAnswer([]byte(`{"result":"ok"}`), s.ID, testkit.Random("nonce"))
	if err != nil {
		t.Fatal(err)
	}
	if len(answer) != pushenv.AnswerSize {
		t.Errorf("the answer is %d bytes, want %d", len(answer), pushenv.AnswerSize)
	}
	if got, err := s.OpenAnswer(answer); err != nil || string(got) != `{"result":"ok"}` {
		t.Errorf("got %q, %v; want the relay's answer", got, err)
	}
}

func TestNewRequestID(t *testing.T) {
	random := testkit.Random("request IDs")
	a, err := pushenv.NewRequestID(random)
	if err != nil {
		t.Fatal(err)
	}
	b, err := pushenv.NewRequestID(random)
	if err != nil {
		t.Fatal(err)
	}
	if a == b {
		t.Error("two request IDs from one source are the same")
	}
	if _, err := pushenv.NewRequestID(bytes.NewReader(make([]byte, 15))); err == nil {
		t.Error("a request ID from a source that ran out: got nil, want its error")
	}
}
