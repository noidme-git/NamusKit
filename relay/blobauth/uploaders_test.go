package blobauth_test

import (
	"errors"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// mustAllowlist is the allowlist of keys, which the test gives right.
func mustAllowlist(t *testing.T, keys ...string) blobauth.Uploaders {
	t.Helper()
	uploaders, err := blobauth.Allowlist(keys...)
	if err != nil {
		t.Fatalf("Allowlist: %v", err)
	}
	return uploaders
}

func TestUploaders(t *testing.T) {
	alice, bob := nostrtest.NewSigner("alice"), nostrtest.NewSigner("bob")
	knowsBob := &contracttest.KnownKeys{}
	knowsBob.Know(bob.PublicKey(), time.Time{})
	tests := []struct {
		name      string
		uploaders blobauth.Uploaders
		signer    nostrtest.Signer
		want      error
	}{
		{"anyone, a key never seen", blobauth.Anyone(), bob, nil},
		{"an allowlist, a key on it", mustAllowlist(t, alice.PublicKey(), bob.PublicKey()), bob, nil},
		{"an allowlist, a key not on it", mustAllowlist(t, alice.PublicKey()), bob, blobauth.NotAnUploader},
		{"an empty allowlist", mustAllowlist(t), alice, blobauth.NotAnUploader},
		{"the relay's known keys, one it knows", blobauth.RelayKnown(knowsBob), bob, nil},
		{"the relay's known keys, one it doesn't", blobauth.RelayKnown(knowsBob), alice, blobauth.NotAnUploader},
		{"no known keys to ask", blobauth.RelayKnown(nil), bob, blobauth.NotAnUploader},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			auth := newAuth(t, testkit.NewManualClock(time.Unix(checkedAt, 0)),
				blobauth.Config{Uploaders: test.uploaders})
			for _, use := range []func(string, blobauth.Request) (nostr.Event, error){auth.Check, auth.Accept} {
				if _, err := use(header(t, authorization(t, test.signer, nil)), uploadPhoto); !errors.Is(err,
					test.want) {
					t.Errorf("got %v, want %v", err, test.want)
				}
			}
		})
	}
}

// A seller's first photo is uploaded before their first listing, so no event of theirs is on the relay yet: their
// login to the relay's gate is what makes their key known, for as long as the login lasts.
func TestRelayKnownTakesANewSellersFirstUploadOnceTheyLogIn(t *testing.T) {
	clock := testkit.NewManualClock(time.Unix(checkedAt, 0))
	known := &contracttest.KnownKeys{}
	auth := newAuth(t, clock, blobauth.Config{Uploaders: blobauth.RelayKnown(known)})
	seller := nostrtest.NewSigner("a new seller")
	upload := func(content string) error {
		_, err := auth.Accept(header(t, authorization(t, seller, func(e *nostr.Event) {
			e.CreatedAt = clock.Now().Unix()
			e.Content = content
			withTag("expiration", strconv.FormatInt(e.CreatedAt+int64(maxLife.Seconds()), 10))(e)
		})), uploadPhoto)
		return err
	}
	if err := upload("before logging in"); !errors.Is(err, blobauth.NotAnUploader) {
		t.Fatalf("before the login: got %v, want NotAnUploader", err)
	}
	known.Know(seller.PublicKey(), clock.Now().Add(time.Hour))
	if err := upload("once logged in"); err != nil {
		t.Fatalf("once logged in: got %v, want it to pass", err)
	}
	clock.Advance(time.Hour)
	if err := upload("once the login has lapsed"); !errors.Is(err, blobauth.NotAnUploader) {
		t.Errorf("once the login lapsed: got %v, want NotAnUploader", err)
	}
	if asked := known.Asked(); len(asked) != 3 || asked[0] != seller.PublicKey() {
		t.Errorf("the keys asked about: got %d, want the seller's 3 times", len(asked))
	}
}

// Who may upload decides every request that stores a blob, and those alone: whose a blob is decides a deletion,
// which isn't the check's to say.
func TestUploadersDecideTheRequestsThatStore(t *testing.T) {
	auth := newAuth(t, testkit.NewManualClock(time.Unix(checkedAt, 0)),
		blobauth.Config{Uploaders: mustAllowlist(t, nostrtest.NewSigner("alice").PublicKey())})
	bob := nostrtest.NewSigner("bob")
	tests := []struct {
		verb blobauth.Verb
		want error
	}{
		{blobauth.VerbUpload, blobauth.NotAnUploader},
		{blobauth.VerbMedia, blobauth.NotAnUploader},
		{blobauth.VerbDelete, nil},
		{blobauth.VerbGet, nil},
	}
	for _, test := range tests {
		t.Run(string(test.verb), func(t *testing.T) {
			credential := header(t, authorization(t, bob, withTag("t", string(test.verb))))
			testkit.CheckSeeds(t, "FuzzCheck", []byte(credential))
			if _, err := auth.Check(credential, blobauth.Request{Verb: test.verb, Hash: photo}); !errors.Is(err,
				test.want) {
				t.Errorf("from a key that may not upload: got %v, want %v", err, test.want)
			}
		})
	}
}

// The relay is asked about a key only once its signature proves the request is that key's, and a refusal leaves
// nothing remembered: the same authorization passes once the key is known.
func TestRelayKnownIsAskedOnlyForProvenKeys(t *testing.T) {
	bob := nostrtest.NewSigner("bob")
	known := &contracttest.KnownKeys{}
	auth := newAuth(t, testkit.NewManualClock(time.Unix(checkedAt, 0)),
		blobauth.Config{Uploaders: blobauth.RelayKnown(known)})
	forged := authorization(t, nostrtest.NewSigner("mallory"), nil)
	forged.PubKey = bob.PublicKey()
	forged.ID = forged.ComputeID()
	if _, err := auth.Accept(header(t, forged), uploadPhoto); !errors.Is(err, nostr.BadSignature) {
		t.Fatalf("a forged authorization: got %v, want BadSignature", err)
	}
	if asked := known.Asked(); len(asked) != 0 {
		t.Fatalf("the relay was asked about %d keys for a forged authorization; want none", len(asked))
	}
	credential := header(t, authorization(t, bob, nil))
	if _, err := auth.Accept(credential, uploadPhoto); !errors.Is(err, blobauth.NotAnUploader) {
		t.Fatalf("before bob is known: got %v, want NotAnUploader", err)
	}
	known.Know(bob.PublicKey(), time.Time{})
	if _, err := auth.Accept(credential, uploadPhoto); err != nil {
		t.Errorf("the same authorization once bob is known: got %v, want it to pass", err)
	}
	if asked := known.Asked(); !slices.Equal(asked, []string{bob.PublicKey(), bob.PublicKey()}) {
		t.Errorf("the keys asked about: got %d, want bob's twice", len(asked))
	}
}

func TestAllowlistRefusesKeysThatArentHex(t *testing.T) {
	alice := nostrtest.NewSigner("alice").PublicKey()
	for _, key := range []string{"", alice[:63], alice + "0", strings.ToUpper(alice), "npub1" + alice[:58]} {
		if _, err := blobauth.Allowlist(alice, key); !errors.Is(err, blobauth.ErrConfig) {
			t.Errorf("Allowlist with a key of %d characters: got %v, want ErrConfig", len(key), err)
		}
	}
}

func TestNewRefusesNoUploaders(t *testing.T) {
	config := blobauth.Config{Servers: []string{server}, MaxLife: maxLife}
	if _, err := blobauth.New(config, func() time.Time { return time.Unix(checkedAt, 0) }); !errors.Is(err,
		blobauth.ErrConfig) {
		t.Errorf("New: got %v, want ErrConfig", err)
	}
}
