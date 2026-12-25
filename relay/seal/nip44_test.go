package seal_test

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/seal"
)

// nip44File is nip44.vectors.json's shape (testdata/README.md).
type nip44File struct {
	V2 struct {
		Valid struct {
			GetConversationKey []struct {
				Sec1            string `json:"sec1"`
				Pub2            string `json:"pub2"`
				ConversationKey string `json:"conversation_key"`
			} `json:"get_conversation_key"`
			GetMessageKeys struct {
				ConversationKey string `json:"conversation_key"`
				Keys            []struct {
					Nonce       string `json:"nonce"`
					ChachaKey   string `json:"chacha_key"`
					ChachaNonce string `json:"chacha_nonce"`
					HMACKey     string `json:"hmac_key"`
				} `json:"keys"`
			} `json:"get_message_keys"`
			CalcPaddedLen  [][2]int `json:"calc_padded_len"`
			EncryptDecrypt []struct {
				Sec1            string `json:"sec1"`
				Sec2            string `json:"sec2"`
				ConversationKey string `json:"conversation_key"`
				Nonce           string `json:"nonce"`
				Plaintext       string `json:"plaintext"`
				Payload         string `json:"payload"`
			} `json:"encrypt_decrypt"`
			EncryptDecryptLongMsg []longMessage `json:"encrypt_decrypt_long_msg"`
		} `json:"valid"`
		Invalid struct {
			EncryptMsgLengths  []int `json:"encrypt_msg_lengths"`
			GetConversationKey []struct {
				Sec1 string `json:"sec1"`
				Pub2 string `json:"pub2"`
				Note string `json:"note"`
			} `json:"get_conversation_key"`
			Decrypt []struct {
				ConversationKey string `json:"conversation_key"`
				Nonce           string `json:"nonce"`
				Plaintext       string `json:"plaintext"`
				Payload         string `json:"payload"`
				Note            string `json:"note"`
			} `json:"decrypt"`
		} `json:"invalid"`
	} `json:"v2"`
}

// longMessage is a text too long to write out: a pattern repeated, with the checksums of the text and of its
// payload.
type longMessage struct {
	ConversationKey string `json:"conversation_key"`
	Nonce           string `json:"nonce"`
	Pattern         string `json:"pattern"`
	Repeat          int    `json:"repeat"`
	PlaintextSHA256 string `json:"plaintext_sha256"`
	PayloadSHA256   string `json:"payload_sha256"`
}

// nip44VectorsSHA256 is the checksum the NIP-44 specification publishes for its vectors file.
const nip44VectorsSHA256 = "269ed0f69e4c192512cc779e78c555090cebc7c785b609e338a62afc3ce25040"

// readNIP44Vectors reads the vectors file, once its checksum is the published one.
func readNIP44Vectors(t *testing.T) nip44File {
	t.Helper()
	data, err := os.ReadFile("testdata/nip44.vectors.json")
	if err != nil {
		t.Fatal(err)
	}
	if sum := sha256.Sum256(data); hex.EncodeToString(sum[:]) != nip44VectorsSHA256 {
		t.Fatalf("the vectors file's SHA-256 is %x; NIP-44 publishes %s", sum, nip44VectorsSHA256)
	}
	var vectors nip44File
	if err := json.Unmarshal(data, &vectors); err != nil {
		t.Fatal(err)
	}
	return vectors
}

// unhex decodes hex the vectors give.
func unhex(t *testing.T, text string) []byte {
	t.Helper()
	data, err := hex.DecodeString(text)
	if err != nil {
		t.Fatalf("hex %q: %v", text, err)
	}
	return data
}

// holder is the holder of a secret key the vectors give in hex, with no randomness: none of these tests signs.
func holder(t *testing.T, secretKey string) *seal.LocalHolder {
	t.Helper()
	made, err := seal.NewLocalHolder([]byte(secretKey), bytes.NewReader(nil))
	if err != nil {
		t.Fatalf("NewLocalHolder: %v", err)
	}
	return made
}

// agree is the conversation key the holder of secretKey shares with peer.
func agree(t *testing.T, secretKey, peer string) seal.ConversationKey {
	t.Helper()
	key, err := holder(t, secretKey).ConversationKey(context.Background(), peer)
	if err != nil {
		t.Fatalf("ConversationKey: %v", err)
	}
	return key
}

// encrypt is text encrypted with the nonce the vectors give, read as the key's randomness.
func encrypt(t *testing.T, key seal.ConversationKey, text, nonce string) string {
	t.Helper()
	payload, err := key.Encrypt(text, bytes.NewReader(unhex(t, nonce)))
	if err != nil {
		t.Fatalf("Encrypt: %v", err)
	}
	return payload
}

// sameKey checks that two conversation keys are one, by what they do: the same text and nonce give the same payload.
func sameKey(t *testing.T, got, want seal.ConversationKey) {
	t.Helper()
	nonce := strings.Repeat("00", 32)
	if encrypt(t, got, "the same key?", nonce) != encrypt(t, want, "the same key?", nonce) {
		t.Error("the keys differ")
	}
}

func TestConversationKeysMeetNIP44sVectors(t *testing.T) {
	vectors := readNIP44Vectors(t).V2.Valid.GetConversationKey
	if len(vectors) != 35 {
		t.Fatalf("%d conversation keys; NIP-44 publishes 35", len(vectors))
	}
	for index, vector := range vectors {
		t.Run(fmt.Sprint(index), func(t *testing.T) {
			sameKey(t, agree(t, vector.Sec1, vector.Pub2), seal.NewConversationKey(unhex(t, vector.ConversationKey)))
		})
	}
}

// A secret key above or at the curve's order, or 0, isn't a key; a public key with no point, or a point of the
// curve's twist, isn't one either.
func TestConversationKeysRefuseNIP44sInvalidKeys(t *testing.T) {
	for _, vector := range readNIP44Vectors(t).V2.Invalid.GetConversationKey {
		t.Run(vector.Note, func(t *testing.T) {
			made, err := seal.NewLocalHolder([]byte(vector.Sec1), bytes.NewReader(nil))
			if strings.HasPrefix(vector.Note, "sec1") {
				if !errors.Is(err, seal.NotASecretKey) {
					t.Errorf("NewLocalHolder: got %v, want NotASecretKey", err)
				}
				return
			}
			if err != nil {
				t.Fatalf("NewLocalHolder: %v", err)
			}
			if _, err := made.ConversationKey(context.Background(), vector.Pub2); !errors.Is(err, seal.NotAPublicKey) {
				t.Errorf("ConversationKey: got %v, want NotAPublicKey", err)
			}
		})
	}
}

func TestMessageKeysMeetNIP44sVectors(t *testing.T) {
	vectors := readNIP44Vectors(t).V2.Valid.GetMessageKeys
	key := seal.NewConversationKey(unhex(t, vectors.ConversationKey))
	for _, vector := range vectors.Keys {
		chachaKey, chachaNonce, hmacKey := seal.MessageKeys(key, unhex(t, vector.Nonce))
		if hex.EncodeToString(chachaKey) != vector.ChachaKey || hex.EncodeToString(chachaNonce) != vector.ChachaNonce ||
			hex.EncodeToString(hmacKey) != vector.HMACKey {
			t.Errorf("nonce %s: got %x, %x, %x; want %s, %s, %s", vector.Nonce, chachaKey, chachaNonce, hmacKey,
				vector.ChachaKey, vector.ChachaNonce, vector.HMACKey)
		}
	}
}

// Each length's padding, as the payload's size shows it: the version, the nonce, the length (two bytes, or six past
// 65,535), the padded text and the MAC.
func TestPaddingMeetsNIP44sVectors(t *testing.T) {
	key := seal.NewConversationKey(bytes.Repeat([]byte{7}, 32)).WithLimits(seal.Limits{MaxEncrypted: 1 << 20})
	for _, vector := range readNIP44Vectors(t).V2.Valid.CalcPaddedLen {
		length, padded := vector[0], vector[1]
		payload := encrypt(t, key, strings.Repeat("a", length), strings.Repeat("11", 32))
		data, err := base64.StdEncoding.DecodeString(payload)
		if err != nil {
			t.Fatal(err)
		}
		prefix := 2
		if length > 65535 {
			prefix = 6
		}
		if got := len(data) - 1 - 32 - prefix - 32; got != padded {
			t.Errorf("%d bytes: padded to %d, want %d", length, got, padded)
		}
	}
}

func TestEncryptDecryptMeetsNIP44sVectors(t *testing.T) {
	for index, vector := range readNIP44Vectors(t).V2.Valid.EncryptDecrypt {
		t.Run(fmt.Sprint(index), func(t *testing.T) {
			sender, recipient := holder(t, vector.Sec1), holder(t, vector.Sec2)
			key := agree(t, vector.Sec1, recipient.PublicKey())
			sameKey(t, key, seal.NewConversationKey(unhex(t, vector.ConversationKey)))
			if got := encrypt(t, key, vector.Plaintext, vector.Nonce); got != vector.Payload {
				t.Errorf("Encrypt: got %s, want %s", got, vector.Payload)
			}
			text, err := agree(t, vector.Sec2, sender.PublicKey()).Decrypt(vector.Payload)
			if err != nil || text != vector.Plaintext {
				t.Errorf("Decrypt: got %q, %v; want %q", text, err, vector.Plaintext)
			}
		})
	}
}

// checkLongMessage encrypts and decrypts a long message with key and checks both checksums.
func checkLongMessage(t *testing.T, key seal.ConversationKey, message longMessage) {
	t.Helper()
	text := strings.Repeat(message.Pattern, message.Repeat)
	if sum := sha256.Sum256([]byte(text)); hex.EncodeToString(sum[:]) != message.PlaintextSHA256 {
		t.Fatalf("the text's SHA-256 is %x, want %s", sum, message.PlaintextSHA256)
	}
	payload := encrypt(t, key, text, message.Nonce)
	if sum := sha256.Sum256([]byte(payload)); hex.EncodeToString(sum[:]) != message.PayloadSHA256 {
		t.Errorf("the payload's SHA-256 is %x, want %s", sum, message.PayloadSHA256)
	}
	if opened, err := key.Decrypt(payload); err != nil || opened != text {
		t.Errorf("Decrypt: %d bytes, %v; want the %d bytes", len(opened), err, len(text))
	}
}

func TestLongMessagesMeetNIP44sVectors(t *testing.T) {
	for _, message := range readNIP44Vectors(t).V2.Valid.EncryptDecryptLongMsg {
		t.Run(fmt.Sprintf("%d of %q", message.Repeat, message.Pattern), func(t *testing.T) {
			checkLongMessage(t, seal.NewConversationKey(unhex(t, message.ConversationKey)), message)
		})
	}
}

// sixByteMessages are texts of 65,536 bytes and more, which NIP-44 carries with a six-byte length and its published
// vectors don't cover yet, encrypted by nostr-tools 2.26.1 (github.com/nbd-wtf/nostr-tools, released into the public
// domain under the Unlicense), as the Swift kits' tests give them (NIP44ExtendedLengthVectors.swift).
func sixByteMessages() []longMessage {
	return []longMessage{
		{ConversationKey: "8fc262099ce0d0bb9b89bac05bb9e04f9bc0090acc181fef6840ccee470371ed",
			Nonce: "a46bcb2c943cd6bb717588c9e5a7e738edf6ed14ec5f5344caa6ef56f0b9cff7", Pattern: "x", Repeat: 65536,
			PlaintextSHA256: "1f8745f0d2d1387ec1af2211a3cf417b2e9e885e853472649c1d979d0e9370e3",
			PayloadSHA256:   "bbf7ad936a77e1c34240b26324c859d55dfe67d9f6faeedef244df1643b2a0d0"},
		{ConversationKey: "7fc540779979e472bb8d12480b443d1e5eb1098eae546ef2390bee499bbf46be",
			Nonce: "44905e82105c20de9a2f6cd385a0d541e6bcc10601d12481ff3a7575dc622033", Pattern: "🦄", Repeat: 25000,
			PlaintextSHA256: "e84083bc436d0aeb93d79a4778d4d9d7fc328a183a318588602db327daeac7d6",
			PayloadSHA256:   "527917f8330ca3ac6b94bdef662bc0e36795b282cbd87f261a95b2c2f4f64a6d"},
	}
}

// Past 65,535 bytes a key encrypts only once its limit is raised, and decrypts within its default of 1 MiB: what
// another implementation encrypts with the six-byte length opens here, and what this encrypts is byte for byte
// nostr-tools'.
func TestSixByteLengthMeetsNostrToolsPayloads(t *testing.T) {
	for _, message := range sixByteMessages() {
		t.Run(fmt.Sprintf("%d of %q", message.Repeat, message.Pattern), func(t *testing.T) {
			key := seal.NewConversationKey(unhex(t, message.ConversationKey))
			text := strings.Repeat(message.Pattern, message.Repeat)
			if _, err := key.Encrypt(text, bytes.NewReader(unhex(t, message.Nonce))); !errors.Is(err,
				seal.PlaintextLength) {
				t.Errorf("Encrypt within the default limit: got %v, want PlaintextLength", err)
			}
			checkLongMessage(t, key.WithLimits(seal.Limits{MaxEncrypted: 200_000}), message)
		})
	}
}

// What NIP-44 refuses to encrypt: no text, and more than the two-byte length carries, which a key's default limit
// keeps to.
func TestEncryptRefusesNIP44sInvalidLengths(t *testing.T) {
	key := seal.NewConversationKey(bytes.Repeat([]byte{7}, 32))
	for _, length := range readNIP44Vectors(t).V2.Invalid.EncryptMsgLengths {
		if _, err := key.Encrypt(strings.Repeat("a", length), bytes.NewReader(make([]byte, 32))); !errors.Is(err,
			seal.PlaintextLength) {
			t.Errorf("%d bytes: got %v, want PlaintextLength", length, err)
		}
	}
}

// Each payload NIP-44 refuses, refused for the reason its note gives.
func TestDecryptRefusesNIP44sInvalidPayloads(t *testing.T) {
	reasons := []struct {
		note string
		want error
	}{
		{"unknown encryption version", seal.UnknownVersion},
		{"invalid base64", seal.MalformedPayload},
		{"invalid MAC", seal.AuthenticationFailed},
		{"invalid padding", seal.BadPadding},
		{"invalid payload length", seal.MalformedPayload},
	}
	for index, vector := range readNIP44Vectors(t).V2.Invalid.Decrypt {
		t.Run(fmt.Sprintf("%d %s", index, vector.Note), func(t *testing.T) {
			var want error
			for _, reason := range reasons {
				if strings.HasPrefix(vector.Note, reason.note) {
					want = reason.want
					break
				}
			}
			if want == nil {
				t.Fatalf("no reason for the note %q", vector.Note)
			}
			text, err := seal.NewConversationKey(unhex(t, vector.ConversationKey)).Decrypt(vector.Payload)
			if !errors.Is(err, want) || text != "" {
				t.Errorf("got %q, %v; want %v", text, err, want)
			}
		})
	}
}

// A payload holding more text than the key decrypts is refused, and one too long to hold that much is refused before
// it's decoded; a key's limits are its own, so another key keeps its defaults.
func TestDecryptKeepsToItsLimit(t *testing.T) {
	message := readNIP44Vectors(t).V2.Valid.EncryptDecryptLongMsg[0]
	key := seal.NewConversationKey(unhex(t, message.ConversationKey))
	payload := encrypt(t, key, strings.Repeat(message.Pattern, message.Repeat), message.Nonce)
	small := key.WithLimits(seal.Limits{MaxDecrypted: 65000})
	if _, err := small.Decrypt(payload); !errors.Is(err, seal.PlaintextLength) {
		t.Errorf("65,535 bytes with a limit of 65,000: got %v, want PlaintextLength", err)
	}
	if _, err := small.Decrypt(strings.Repeat("A", 1<<20)); !errors.Is(err, seal.PlaintextLength) {
		t.Errorf("a payload of 1 MiB with a limit of 65,000: got %v, want PlaintextLength", err)
	}
	if _, err := key.Decrypt(payload); err != nil {
		t.Errorf("with the default limits: %v", err)
	}
}

// Text that isn't UTF-8 isn't encrypted, a key that wasn't made, the zero ConversationKey, does nothing, and nothing
// is encrypted without randomness: with no reader at all, or one that fails.
func TestConversationKeyRefusesWhatIsntText(t *testing.T) {
	key := seal.NewConversationKey(bytes.Repeat([]byte{7}, 32))
	if _, err := key.Encrypt("\xff\xfe", bytes.NewReader(make([]byte, 32))); !errors.Is(err, seal.NotText) {
		t.Errorf("Encrypt of bytes that aren't UTF-8: got %v, want NotText", err)
	}
	var none seal.ConversationKey
	if _, err := none.Encrypt("a", bytes.NewReader(make([]byte, 32))); !errors.Is(err, seal.NoConversationKey) {
		t.Errorf("Encrypt with no key: got %v, want NoConversationKey", err)
	}
	if _, err := none.Decrypt(encrypt(t, key, "a", strings.Repeat("00", 32))); !errors.Is(err,
		seal.NoConversationKey) {
		t.Errorf("Decrypt with no key: got %v, want NoConversationKey", err)
	}
	for name, random := range map[string]io.Reader{"no reader": nil, "a failing reader": failingReader{}} {
		if _, err := key.Encrypt("a", random); !errors.Is(err, seal.NoRandomness) {
			t.Errorf("Encrypt with %s: got %v, want NoRandomness", name, err)
		}
	}
}

// A conversation key prints no key with any verb, alone or inside a struct.
func TestConversationKeyPrintsNoKey(t *testing.T) {
	secret := bytes.Repeat([]byte{0xab}, 32)
	key := seal.NewConversationKey(secret)
	held := struct {
		Key   seal.ConversationKey
		inner seal.ConversationKey
	}{key, key}
	for _, format := range []string{"%v", "%+v", "%#v", "%s", "%x", "%X", "%q", "%d"} {
		for _, value := range []any{key, &key, held} {
			text := fmt.Sprintf(format, value)
			if strings.Contains(strings.ToLower(text), "abab") || strings.Contains(text, "171, 171") ||
				strings.Contains(text, "171 171") {
				t.Errorf("%s of %T prints the key: %s", format, value, text)
			}
		}
	}
}
