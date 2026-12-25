package rights_test

import (
	"crypto/ed25519"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/rights"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// receiver is the name the relay's operator gives the rights system to sign its orders for.
const receiver = "wss://relay.example.org"

// erasingKey is the key an order in these tests erases, as 64 lowercase hex digits.
const erasingKey = "7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e"

// testKey is an Ed25519 key worked out from a seed, the same on every run: a stand-in for a rights system's.
func testKey(seed string) ed25519.PrivateKey {
	sum := sha256.Sum256([]byte(seed))
	return ed25519.NewKeyFromSeed(sum[:])
}

// orderAt is an erasure order's body, dated at.
func orderAt(at time.Time) []byte {
	return []byte(`{"id":"erasure-41","key":"` + erasingKey + `","at":` + strconv.FormatInt(at.Unix(), 10) + `}`)
}

// signOrder is key's signature of order for the receiver named, as a rights system signs an order: of the line
// "rights erasure order v1", the receiver's name on the next line, and then the order, as 128 lowercase hex digits.
func signOrder(key ed25519.PrivateKey, to string, order []byte) string {
	message := append([]byte("rights erasure order v1\n"+to+"\n"), order...)
	return hex.EncodeToString(ed25519.Sign(key, message))
}

// erasures takes the orders the seed "rights system"'s key signs for receiver.
func erasures(t *testing.T) rights.Erasures {
	t.Helper()
	e, err := rights.NewErasures(rights.ErasureOptions{Key: testKey("rights system").Public().(ed25519.PublicKey),
		Receiver: receiver})
	if err != nil {
		t.Fatalf("NewErasures: %v", err)
	}
	return e
}

func TestAnErasureOrderItsRightsSystemSignedIsTaken(t *testing.T) {
	now := openedAt()
	order := orderAt(now.Add(-time.Minute))
	erasure, err := erasures(t).Verify(order, signOrder(testKey("rights system"), receiver, order), now)
	if err != nil {
		t.Fatalf("Verify: %v", err)
	}
	want := rights.Erasure{ID: "erasure-41", Key: erasingKey, At: now.Add(-time.Minute)}
	if erasure != want {
		t.Errorf("Verify = %+v; want %+v", erasure, want)
	}
}

func TestAnErasureOrderWithABadSignatureIsRefused(t *testing.T) {
	now := openedAt()
	order := orderAt(now)
	good := signOrder(testKey("rights system"), receiver, order)
	changed := []byte(strings.Replace(string(order), "erasure-41", "erasure-42", 1))
	tests := []struct {
		name      string
		order     []byte
		signature string
	}{
		{"signed by another key", order, signOrder(testKey("someone else"), receiver, order)},
		{"signed for another receiver", order, signOrder(testKey("rights system"), "wss://other.example.net", order)},
		{"changed after it was signed", changed, good},
		{"signed without the order's first line", order,
			hex.EncodeToString(ed25519.Sign(testKey("rights system"), append([]byte(receiver+"\n"), order...)))},
		{"no signature", order, ""},
		{"a signature in capitals", order, strings.ToUpper(good)},
		{"a signature cut short", order, good[:126]},
		{"a signature that isn't hex", order, "zz" + good[2:]},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			erasure, err := erasures(t).Verify(test.order, test.signature, now)
			if !errors.Is(err, rights.WrongSignature) {
				t.Errorf("Verify = %+v, %v; want WrongSignature", erasure, err)
			}
		})
	}
}

func TestTheZeroErasuresTakesNoOrder(t *testing.T) {
	order := orderAt(openedAt())
	erasure, err := rights.Erasures{}.Verify(order, signOrder(testKey("rights system"), "", order), openedAt())
	if !errors.Is(err, rights.WrongSignature) {
		t.Errorf("Verify = %+v, %v; want WrongSignature", erasure, err)
	}
}

func TestAnErasureOrderDatedOutsideTheWindowIsRefused(t *testing.T) {
	now := openedAt()
	tests := []struct {
		name string
		at   time.Time
		take bool
	}{
		{"as old as the window", now.Add(-5 * time.Minute), true},
		{"older than the window", now.Add(-5*time.Minute - time.Second), false},
		{"as far ahead as the window", now.Add(5 * time.Minute), true},
		{"further ahead than the window", now.Add(5*time.Minute + time.Second), false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			order := orderAt(test.at)
			testkit.CheckSeeds(t, "FuzzVerify", order)
			_, err := erasures(t).Verify(order, signOrder(testKey("rights system"), receiver, order), now)
			if test.take && err != nil || !test.take && !errors.Is(err, rights.OutsideWindow) {
				t.Errorf("Verify: %v; taken %v", err, test.take)
			}
		})
	}
}

func TestASignedOrderThatIsntOneIsRefusedAtItsPath(t *testing.T) {
	now := openedAt()
	at := strconv.FormatInt(now.Unix(), 10)
	tests := []struct {
		name  string
		order string
		path  string
		want  strict.Problem
	}{
		{"no ID", `{"key":"` + erasingKey + `","at":` + at + `}`, "$.id", rights.NoValue},
		{"an ID with a space", `{"id":"erasure 41","key":"` + erasingKey + `","at":` + at + `}`, "$.id",
			rights.BadOrderID},
		{"an ID too long", `{"id":"` + strings.Repeat("e", 129) + `","key":"` + erasingKey + `","at":` + at + `}`,
			"$.id", rights.BadOrderID},
		{"no key", `{"id":"erasure-41","at":` + at + `}`, "$.key", rights.NoValue},
		{"a key in capitals", `{"id":"erasure-41","key":"` + strings.ToUpper(erasingKey) + `","at":` + at + `}`,
			"$.key", nostr.NotLowercaseHex},
		{"no date", `{"id":"erasure-41","key":"` + erasingKey + `"}`, "$.at", rights.NoValue},
		{"a key it doesn't know", `{"id":"erasure-41","key":"` + erasingKey + `","at":` + at + `,"why":"x"}`,
			"$.why", strict.UnknownKey},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			order := []byte(test.order)
			testkit.CheckSeeds(t, "FuzzVerify", order)
			_, err := erasures(t).Verify(order, signOrder(testKey("rights system"), receiver, order), now)
			var refusals strict.Errors
			if !errors.As(err, &refusals) || len(refusals) != 1 || refusals[0].Path != test.path ||
				refusals[0].Problem != test.want {
				t.Errorf("Verify: %v; want %s: %s", err, test.path, test.want)
			}
		})
	}
}

func TestNewErasuresRefusesAKeyOrAReceiverThatIsntOne(t *testing.T) {
	key := testKey("rights system").Public().(ed25519.PublicKey)
	tests := []struct {
		name    string
		options rights.ErasureOptions
	}{
		{"no key", rights.ErasureOptions{Receiver: receiver}},
		{"a key cut short", rights.ErasureOptions{Key: key[:31], Receiver: receiver}},
		{"no receiver", rights.ErasureOptions{Key: key}},
		{"a receiver with a space", rights.ErasureOptions{Key: key, Receiver: "relay one"}},
		{"a receiver with a line break", rights.ErasureOptions{Key: key, Receiver: "relay\none"}},
		{"a window below zero", rights.ErasureOptions{Key: key, Receiver: receiver, Window: -time.Second}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if _, err := rights.NewErasures(test.options); !errors.Is(err, rights.ErrErasureOptions) {
				t.Errorf("NewErasures: %v; want ErrErasureOptions", err)
			}
		})
	}
}

func TestNewErasuresKeepsItsOwnCopyOfTheKey(t *testing.T) {
	key := append(ed25519.PublicKey(nil), testKey("rights system").Public().(ed25519.PublicKey)...)
	e, err := rights.NewErasures(rights.ErasureOptions{Key: key, Receiver: receiver})
	if err != nil {
		t.Fatalf("NewErasures: %v", err)
	}
	copy(key, testKey("someone else").Public().(ed25519.PublicKey))
	order := orderAt(openedAt())
	if _, err := e.Verify(order, signOrder(testKey("rights system"), receiver, order), openedAt()); err != nil {
		t.Errorf("Verify after the caller's key changed: %v; want the key it was made with", err)
	}
}
