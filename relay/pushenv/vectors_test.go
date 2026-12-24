package pushenv_test

import (
	"bufio"
	"bytes"
	"crypto/ecdh"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"testing/cryptotest"

	"github.com/noidme-git/NamusKit/relay/pushenv"
	"github.com/noidme-git/NamusKit/relay/pushenv/pushenvtest"
)

// The vectors: requests sealed in the format and an answer to each, in testdata/push-envelope.json, one case a line,
// in the shape the kit's relay vectors take. Every key, label and word in them is the tests': each case's server key
// and nonce are the start of SHA-256 over its name and their use, and its labels begin "test-push/". The file is
// made by this test when NAMUSKIT_WRITE_RELAY_VECTORS is 1, and checked on every run.
//
// A case reads: open expect.envelope with input.serverPrivateKey under input.serverKeyID and the labels, which gives
// input.request and expect.answerKey; seal input.answer with that key, input.answerNonce and input.requestID as the
// associated data, which gives expect.sealedAnswer; and that opens, as the request's answer, to input.answer. Bytes are
// lowercase hex, the labels too, as in the kit's own relay vectors; the JSON is text.

// vectorsFile is the vectors' file, from this package's folder, with slashes.
const vectorsFile = "testdata/push-envelope.json"

// sample is one case as the tests write it: the rest of its line comes from its name.
type sample struct {
	name         string
	keyID        byte
	requestLabel string
	answerLabel  string
	requestID    string // hex
	request      string
	answer       string
}

// samples are the cases, in the file's order. Each request's JSON carries its ID as "id", in unpadded base64url, as
// a sender writes it.
func samples() []sample {
	const v1, v2 = "test-push/v1/", "test-push/v2/"
	longestRequestEnd := `","id":"MDEyMzQ1Njc4OTo7PD0-Pw","op":"push","ts":1767225600}`
	longestAnswerEnd := `","result":"ok","ts":1767225600}`
	return []sample{
		{"hello", 1, v1 + "req", v1 + "resp", "000102030405060708090a0b0c0d0e0f",
			`{"id":"AAECAwQFBgcICQoLDA0ODw","op":"hello","ts":1767225600}`, `{"result":"ok","ts":1767225600}`},
		{"second-key", 2, v1 + "req", v1 + "resp", "101112131415161718191a1b1c1d1e1f",
			`{"id":"EBESExQVFhcYGRobHB0eHw","op":"hello","ts":1767225600}`, `{"result":"ok","ts":1767225600}`},
		{"highest-key-id", 255, v1 + "req", v1 + "resp", "202122232425262728292a2b2c2d2e2f",
			`{"id":"ICEiIyQlJicoKSorLC0uLw","op":"hello","ts":1767225600}`, `{"result":"ok","ts":1767225600}`},
		{"longest-request-and-answer", 1, v1 + "req", v1 + "resp", "303132333435363738393a3b3c3d3e3f",
			`{"fill":"` + strings.Repeat("a", pushenv.MaxRequestJSON-9-len(longestRequestEnd)) + longestRequestEnd,
			`{"fill":"` + strings.Repeat("a", pushenv.MaxAnswerJSON-9-len(longestAnswerEnd)) + longestAnswerEnd},
		{"utf-8-text", 1, v1 + "req", v1 + "resp", "404142434445464748494a4b4c4d4e4f",
			`{"id":"QEFCQ0RFRkdISUpLTE1OTw","op":"note","text":"चाय ☕ café","ts":1767225600}`,
			`{"result":"ok","text":"नमस्ते"}`},
		{"other-labels", 1, v2 + "req", v2 + "resp", "505152535455565758595a5b5c5d5e5f",
			`{"id":"UFFSU1RVVldYWVpbXF1eXw","op":"hello","ts":1767225600}`, `{"result":"ok","ts":1767225600}`},
		{"empty-answer", 1, v1 + "req", v1 + "resp", "606162636465666768696a6b6c6d6e6f",
			`{"id":"YGFiY2RlZmdoaWprbG1ubw","op":"hello","ts":1767225600}`, ``},
	}
}

// caseBytes is the case's own bytes for use: the start of SHA-256 over its name and the use.
func caseBytes(name, use string, count int) []byte {
	sum := sha256.Sum256([]byte("push-envelope/" + name + "/" + use))
	return sum[:count]
}

// vectorLine is one line of the file. Its fields are in the order of their names, as the file sorts its keys.
type vectorLine struct {
	Expect vectorExpect `json:"expect"`
	Input  vectorInput  `json:"input"`
	Name   string       `json:"name"`
	V      int          `json:"v"`
}

// vectorInput is what goes into a case.
type vectorInput struct {
	Answer           string `json:"answer"`
	AnswerLabel      string `json:"answerLabel"`
	AnswerNonce      string `json:"answerNonce"`
	Request          string `json:"request"`
	RequestID        string `json:"requestID"`
	RequestLabel     string `json:"requestLabel"`
	ServerKeyID      byte   `json:"serverKeyID"`
	ServerPrivateKey string `json:"serverPrivateKey"`
}

// vectorExpect is what a case makes.
type vectorExpect struct {
	AnswerKey    string `json:"answerKey"`
	Envelope     string `json:"envelope"`
	SealedAnswer string `json:"sealedAnswer"`
}

// decoded is text in lowercase hex as bytes, failing the test when it isn't.
func decoded(t *testing.T, text string) []byte {
	t.Helper()
	if text != strings.ToLower(text) {
		t.Fatalf("%q isn't lowercase hex", text)
	}
	data, err := hex.DecodeString(text)
	if err != nil {
		t.Fatal(err)
	}
	return data
}

// relayKey is the case's server key, as the relay's side of the format holds it.
func relayKey(t *testing.T, id byte, private []byte) pushenvtest.Key {
	t.Helper()
	key, err := ecdh.X25519().NewPrivateKey(private)
	if err != nil {
		t.Fatal(err)
	}
	return pushenvtest.Key{ID: id, Private: key}
}

// makeLine seals a case afresh into its line: the request with pushenv, and the answer with the relay's side.
func makeLine(t *testing.T, s sample) vectorLine {
	t.Helper()
	labels := pushenv.Labels{Request: []byte(s.requestLabel), Answer: []byte(s.answerLabel)}
	envelope, err := pushenv.New(labels)
	if err != nil {
		t.Fatal(err)
	}
	key := relayKey(t, s.keyID, caseBytes(s.name, "server-key", 32))
	id := pushenv.RequestID(decoded(t, s.requestID))
	sealed, err := envelope.Seal([]byte(s.request), id, key.ServerKey())
	if err != nil {
		t.Fatal(err)
	}
	request, err := pushenvtest.NewRelay(labels, key).Open(sealed.Body)
	if err != nil {
		t.Fatal(err)
	}
	nonce := caseBytes(s.name, "answer-nonce", 12)
	answer, err := request.SealAnswer([]byte(s.answer), id, bytes.NewReader(nonce))
	if err != nil {
		t.Fatal(err)
	}
	return vectorLine{
		Expect: vectorExpect{AnswerKey: hex.EncodeToString(request.AnswerKey[:]),
			Envelope: hex.EncodeToString(sealed.Body), SealedAnswer: hex.EncodeToString(answer)},
		Input: vectorInput{Answer: s.answer, AnswerLabel: hex.EncodeToString([]byte(s.answerLabel)),
			AnswerNonce: hex.EncodeToString(nonce), Request: s.request, RequestID: s.requestID,
			RequestLabel: hex.EncodeToString([]byte(s.requestLabel)), ServerKeyID: s.keyID,
			ServerPrivateKey: hex.EncodeToString(caseBytes(s.name, "server-key", 32))},
		Name: s.name,
		V:    1,
	}
}

// writeVectors makes the file afresh. crypto/hpke takes no reader for its encapsulated keys, so the test's
// randomness is fixed while it seals: the same Go makes the same bytes.
func writeVectors(t *testing.T) {
	cryptotest.SetGlobalRandom(t, 1)
	var file bytes.Buffer
	encoder := json.NewEncoder(&file)
	encoder.SetEscapeHTML(false)
	for _, s := range samples() {
		if err := encoder.Encode(makeLine(t, s)); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.WriteFile(filepath.FromSlash(vectorsFile), file.Bytes(), 0o644); err != nil {
		t.Fatal(err)
	}
}

// readVectors reads the file's lines, strictly: every key a line's shape has, and no other.
func readVectors(t *testing.T) []vectorLine {
	t.Helper()
	file, err := os.Open(filepath.FromSlash(vectorsFile))
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	var lines []vectorLine
	scanner := bufio.NewScanner(file)
	scanner.Buffer(nil, 1<<20)
	for scanner.Scan() {
		decoder := json.NewDecoder(bytes.NewReader(scanner.Bytes()))
		decoder.DisallowUnknownFields()
		var line vectorLine
		if err := decoder.Decode(&line); err != nil {
			t.Fatalf("line %d: %v", len(lines)+1, err)
		}
		lines = append(lines, line)
	}
	if err := scanner.Err(); err != nil {
		t.Fatal(err)
	}
	return lines
}

func TestVectors(t *testing.T) {
	if os.Getenv("NAMUSKIT_WRITE_RELAY_VECTORS") == "1" {
		writeVectors(t)
	}
	lines := readVectors(t)
	want := samples()
	if len(lines) != len(want) {
		t.Fatalf("the file holds %d cases, want %d: make it again", len(lines), len(want))
	}
	for index, line := range lines {
		t.Run(line.Name, func(t *testing.T) {
			checkVector(t, line, want[index])
		})
	}
}

// checkVector checks one line: that it's the sample's, made from the tests' own words, and that the format's two
// sides make and open its bytes.
func checkVector(t *testing.T, line vectorLine, s sample) {
	in, expect := line.Input, line.Expect
	requestLabel, answerLabel := string(decoded(t, in.RequestLabel)), string(decoded(t, in.AnswerLabel))
	if line.V != 1 || line.Name != s.name || in.Request != s.request || in.Answer != s.answer ||
		in.RequestID != s.requestID || in.ServerKeyID != s.keyID || requestLabel != s.requestLabel ||
		answerLabel != s.answerLabel {
		t.Fatalf("the line isn't the case %q as the tests give it: make the file again", s.name)
	}
	if !strings.HasPrefix(requestLabel, "test-push/") || !strings.HasPrefix(answerLabel, "test-push/") {
		t.Errorf("labels %q and %q aren't the tests' own", requestLabel, answerLabel)
	}
	private := decoded(t, in.ServerPrivateKey)
	nonce := decoded(t, in.AnswerNonce)
	if !bytes.Equal(private, caseBytes(s.name, "server-key", 32)) || !bytes.Equal(nonce,
		caseBytes(s.name, "answer-nonce", 12)) {
		t.Error("the server key or the nonce isn't made from the case's name: no other key belongs here")
	}

	labels := pushenv.Labels{Request: []byte(requestLabel), Answer: []byte(answerLabel)}
	request, err := pushenvtest.NewRelay(labels, relayKey(t, in.ServerKeyID, private)).Open(decoded(t, expect.Envelope))
	if err != nil {
		t.Fatal(err)
	}
	if request.KeyID != in.ServerKeyID || string(request.JSON) != in.Request {
		t.Errorf("the envelope opened to key %d and %q, want key %d and the request", request.KeyID, request.JSON,
			in.ServerKeyID)
	}
	if hex.EncodeToString(request.AnswerKey[:]) != expect.AnswerKey {
		t.Errorf("the answer key is %x, want %s", request.AnswerKey, expect.AnswerKey)
	}
	id := pushenv.RequestID(decoded(t, in.RequestID))
	answer, err := request.SealAnswer([]byte(in.Answer), id, bytes.NewReader(nonce))
	if err != nil {
		t.Fatal(err)
	}
	if hex.EncodeToString(answer) != expect.SealedAnswer {
		t.Error("the relay's side sealed the answer to other bytes than the vector's")
	}
	opened, err := pushenv.SealedFor(id, [32]byte(decoded(t, expect.AnswerKey))).OpenAnswer(
		decoded(t, expect.SealedAnswer))
	if err != nil || string(opened) != in.Answer {
		t.Errorf("the sealed answer opened to %q, %v; want the answer", opened, err)
	}
}
