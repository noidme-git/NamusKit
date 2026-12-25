package blobauth_test

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"math"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The server the authorizations below are for, the time it checks them at, and the longest it lets one run.
const (
	server    = "media.example.com"
	checkedAt = 1700000000
	maxLife   = 10 * time.Minute
)

// hashOf is the SHA-256 of data in lowercase hex: a blob's address.
func hashOf(data string) string {
	sum := sha256.Sum256([]byte(data))
	return hex.EncodeToString(sum[:])
}

// photo is the blob the authorizations below name.
var photo = hashOf("a photo")

// uploadPhoto is the request an upload of the photo makes, and getPhoto the one a fetch of it makes.
var (
	uploadPhoto = blobauth.Request{Verb: blobauth.VerbUpload, Hash: photo}
	getPhoto    = blobauth.Request{Verb: blobauth.VerbGet, Hash: photo}
)

// authorization is an upload of the photo to the server as the kit's Blossom client signs one, made a few seconds
// before the check and good for ten minutes, changed by edit, then signed by signer.
func authorization(t *testing.T, signer nostrtest.Signer, edit func(*nostr.Event)) nostr.Event {
	t.Helper()
	event := nostr.Event{CreatedAt: checkedAt - 5, Kind: blobauth.Kind, Content: "Upload a blob", Tags: [][]string{
		{"t", "upload"}, {"x", photo}, {"expiration", strconv.Itoa(checkedAt - 5 + 600)}, {"server", server},
	}}
	if edit != nil {
		edit(&event)
	}
	signed, err := signer.Sign(context.Background(), event)
	if err != nil {
		t.Fatalf("Sign: %v", err)
	}
	return signed
}

// header is the Authorization header that carries event as the kit's client writes it: base64, with its padding.
func header(t *testing.T, event nostr.Event) string {
	t.Helper()
	raw, err := json.Marshal(event)
	if err != nil {
		t.Fatalf("json.Marshal: %v", err)
	}
	return "Nostr " + base64.StdEncoding.EncodeToString(raw)
}

// withTag returns an edit that sets the event's tag named name to values, or drops it when there are none, and keeps
// the event's other tags.
func withTag(name string, values ...string) func(*nostr.Event) {
	return func(e *nostr.Event) {
		var tags [][]string
		for _, tag := range e.Tags {
			if tag[0] != name {
				tags = append(tags, tag)
			}
		}
		for _, value := range values {
			tags = append(tags, []string{name, value})
		}
		e.Tags = tags
	}
}

// newAuth is the server's check, on clock, by config, with the server, the longest life and uploads from anyone where
// config gives none.
func newAuth(t *testing.T, clock *testkit.ManualClock, config blobauth.Config) *blobauth.Auth {
	t.Helper()
	if config.Servers == nil {
		config.Servers = []string{server}
	}
	if config.MaxLife == 0 {
		config.MaxLife = maxLife
	}
	if config.Uploaders == nil {
		config.Uploaders = blobauth.Anyone()
	}
	auth, err := blobauth.New(config, clock.Now)
	if err != nil {
		t.Fatalf("New: %v", err)
	}
	return auth
}

func TestCheckAccepts(t *testing.T) {
	alice := nostrtest.NewSigner("alice")
	tests := []struct {
		name    string
		config  blobauth.Config
		event   func(*nostr.Event)
		request blobauth.Request
	}{
		{"an upload as the kit's client signs it", blobauth.Config{}, nil, uploadPhoto},
		{"a deletion", blobauth.Config{}, withTag("t", "delete"),
			blobauth.Request{Verb: blobauth.VerbDelete, Hash: photo}},
		{"a list, which names no blob", blobauth.Config{}, func(e *nostr.Event) {
			withTag("t", "list")(e)
			withTag("x")(e)
		}, blobauth.Request{Verb: blobauth.VerbList}},
		{"no server tag", blobauth.Config{}, withTag("server"), uploadPhoto},
		{"the server's name in capitals", blobauth.Config{}, withTag("server", "Media.Example.COM"), uploadPhoto},
		{"another server's tag beside this one's", blobauth.Config{}, withTag("server", "files.example.org", server),
			uploadPhoto},
		{"the server's second name", blobauth.Config{Servers: []string{"files.example.org", "MEDIA.example.com"}},
			nil, uploadPhoto},
		{"another blob's x beside this one's", blobauth.Config{}, withTag("x", hashOf("another photo"), photo),
			uploadPhoto},
		{"a get with no x, which covers every blob", blobauth.Config{}, func(e *nostr.Event) {
			withTag("t", "get")(e)
			withTag("x")(e)
		}, getPhoto},
		{"a get with this blob's x", blobauth.Config{}, withTag("t", "get"), getPhoto},
		{"made at the time of the check", blobauth.Config{}, func(e *nostr.Event) { e.CreatedAt = checkedAt },
			uploadPhoto},
		{"expiring a second after the check", blobauth.Config{}, withTag("expiration", strconv.Itoa(checkedAt+1)),
			uploadPhoto},
		{"expiring the longest life after the check", blobauth.Config{},
			withTag("expiration", strconv.Itoa(checkedAt+int(maxLife.Seconds()))), uploadPhoto},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			auth := newAuth(t, testkit.NewManualClock(time.Unix(checkedAt, 0)), test.config)
			credential := header(t, authorization(t, alice, test.event))
			testkit.CheckSeeds(t, "FuzzCheck", []byte(credential))
			event, err := auth.Check(credential, test.request)
			if err != nil {
				t.Fatalf("Check: %v", err)
			}
			if event.PubKey != alice.PublicKey() {
				t.Errorf("PubKey: got %s, want alice's", event.PubKey)
			}
		})
	}
}

func TestCheckRefuses(t *testing.T) {
	alice := nostrtest.NewSigner("alice")
	changed := func(edit func(*nostr.Event)) string { return header(t, authorization(t, alice, edit)) }
	valid := authorization(t, alice, nil)
	signedThenChanged := valid
	signedThenChanged.Content = "changed after signing"
	resigned := authorization(t, nostrtest.NewSigner("bob"), nil)
	resigned.PubKey = alice.PublicKey()
	resigned.ID = resigned.ComputeID()
	tests := []struct {
		name    string
		header  string
		request blobauth.Request
		want    error
	}{
		{"no header", "", uploadPhoto, httpauth.NoCredential},
		{"another scheme", "Bearer " + strings.TrimPrefix(header(t, valid), "Nostr "), uploadPhoto,
			httpauth.NoCredential},
		{"not base64", "Nostr {}", uploadPhoto, httpauth.NotBase64},
		{"base64 of no event", "Nostr " + base64.StdEncoding.EncodeToString([]byte(`{"kind":24242}`)), uploadPhoto,
			httpauth.NotAnEvent},
		{"another kind", changed(func(e *nostr.Event) { e.Kind = httpauth.Kind }), uploadPhoto, blobauth.WrongKind},
		{"no t", changed(withTag("t")), uploadPhoto, blobauth.WrongVerb},
		{"another verb", changed(withTag("t", "delete")), uploadPhoto, blobauth.WrongVerb},
		{"the verb in capitals", changed(withTag("t", "UPLOAD")), uploadPhoto, blobauth.WrongVerb},
		{"two t tags, both the verb", changed(withTag("t", "upload", "upload")), uploadPhoto, blobauth.WrongVerb},
		{"a request with no verb", changed(withTag("t", "")), blobauth.Request{Hash: photo}, blobauth.WrongVerb},
		{"a verb the check doesn't know, which the event names", changed(withTag("t", "purge")),
			blobauth.Request{Verb: "purge", Hash: photo}, blobauth.WrongVerb},
		{"no x", changed(withTag("x")), uploadPhoto, blobauth.WrongBlob},
		{"another blob's x", changed(withTag("x", hashOf("another photo"))), uploadPhoto, blobauth.WrongBlob},
		{"the x in capitals", changed(withTag("x", strings.ToUpper(photo))), uploadPhoto, blobauth.WrongBlob},
		{"an upload that names no blob", changed(withTag("x", "")), blobauth.Request{Verb: blobauth.VerbUpload},
			blobauth.WrongBlob},
		{"a get with another blob's x", changed(func(e *nostr.Event) {
			withTag("t", "get")(e)
			withTag("x", hashOf("another photo"))(e)
		}), getPhoto, blobauth.WrongBlob},
		{"a get that names no blob", changed(withTag("t", "get")), blobauth.Request{Verb: blobauth.VerbGet},
			blobauth.WrongBlob},
		{"a deletion with no x", changed(func(e *nostr.Event) {
			withTag("t", "delete")(e)
			withTag("x")(e)
		}), blobauth.Request{Verb: blobauth.VerbDelete, Hash: photo}, blobauth.WrongBlob},
		{"another server", changed(withTag("server", "files.example.org")), uploadPhoto, blobauth.WrongServer},
		{"a name this server's is the start of", changed(withTag("server", server+".example.org")), uploadPhoto,
			blobauth.WrongServer},
		{"the server's name with a port", changed(withTag("server", server+":443")), uploadPhoto,
			blobauth.WrongServer},
		{"the server's name as a URL", changed(withTag("server", "https://"+server)), uploadPhoto,
			blobauth.WrongServer},
		{"a capital I with a dot, which Unicode lowers to i", changed(withTag("server", "medİa.example.com")),
			uploadPhoto, blobauth.WrongServer},
		{"no expiration", changed(withTag("expiration")), uploadPhoto, blobauth.NoExpiration},
		{"two expirations", changed(withTag("expiration", strconv.Itoa(checkedAt+60), strconv.Itoa(checkedAt+60))),
			uploadPhoto, nostr.BadExpiration},
		{"an expiration that isn't a date", changed(withTag("expiration", "soon")), uploadPhoto,
			nostr.BadExpiration},
		{"expiring at the time of the check", changed(withTag("expiration", strconv.Itoa(checkedAt))), uploadPhoto,
			blobauth.Expired},
		{"expired an hour ago", changed(withTag("expiration", strconv.Itoa(checkedAt-3600))), uploadPhoto,
			blobauth.Expired},
		{"expiring a second past the longest life",
			changed(withTag("expiration", strconv.Itoa(checkedAt+int(maxLife.Seconds())+1))), uploadPhoto,
			blobauth.ExpiresTooLate},
		{"made a second after the check", changed(func(e *nostr.Event) { e.CreatedAt = checkedAt + 1 }), uploadPhoto,
			blobauth.CreatedAhead},
		{"changed after signing", header(t, signedThenChanged), uploadPhoto, nostr.WrongID},
		{"another key's signature", header(t, resigned), uploadPhoto, nostr.BadSignature},
		{"another verb and another key's signature: the verb first",
			header(t, func() nostr.Event { e := resigned; withTag("t", "get")(&e); e.ID = e.ComputeID(); return e }()),
			uploadPhoto, blobauth.WrongVerb},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzCheck", []byte(test.header))
			auth := newAuth(t, testkit.NewManualClock(time.Unix(checkedAt, 0)), blobauth.Config{})
			event, err := auth.Check(test.header, test.request)
			if !errors.Is(err, test.want) {
				t.Errorf("Check: got %.200v, want %v", err, test.want)
			}
			if event.ID != "" {
				t.Errorf("Check returned an event with its refusal")
			}
		})
	}
}

// A client dates its authorization by its own clock. ClockAhead lets one whose clock runs ahead of the server's
// through: its created_at may be that far after the check, and its expiration that much more than MaxLife after it.
// Zero lets neither through, as BUD-11 asks.
func TestCheckAllowsAClockAhead(t *testing.T) {
	alice := nostrtest.NewSigner("alice")
	life := int(maxLife.Seconds())
	tests := []struct {
		name       string
		ahead      time.Duration
		at         time.Duration // the server's clock past checkedAt
		created    int           // the event's created_at, in seconds past checkedAt
		expiration int           // its expiration, in seconds past checkedAt
		want       error
	}{
		{"no allowance, made a second ahead", 0, 0, 1, life, blobauth.CreatedAhead},
		{"no allowance, expiring a second past the longest life", 0, 0, 0, life + 1, blobauth.ExpiresTooLate},
		{"no allowance, a client 300 ms ahead, late in the server's second", 0, 800 * time.Millisecond, 1, 1 + life,
			blobauth.ExpiresTooLate},
		{"a second's allowance, the same client", time.Second, 800 * time.Millisecond, 1, 1 + life, nil},
		{"made the allowance ahead, for the longest life", 2 * time.Second, 0, 2, 2 + life, nil},
		{"made past the allowance", 2 * time.Second, 0, 3, 2 + life, blobauth.CreatedAhead},
		{"expiring past the longest life and the allowance", 2 * time.Second, 0, 0, 3 + life,
			blobauth.ExpiresTooLate},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			clock := testkit.NewManualClock(time.Unix(checkedAt, 0).Add(test.at))
			auth := newAuth(t, clock, blobauth.Config{ClockAhead: test.ahead})
			credential := header(t, authorization(t, alice, func(e *nostr.Event) {
				e.CreatedAt = checkedAt + int64(test.created)
				withTag("expiration", strconv.Itoa(checkedAt+test.expiration))(e)
			}))
			testkit.CheckSeeds(t, "FuzzCheck", []byte(credential))
			if _, err := auth.Check(credential, uploadPhoto); !errors.Is(err, test.want) {
				t.Errorf("Check: got %v, want %v", err, test.want)
			}
		})
	}
}

// An authorization passes until its expiration, on the server's clock, and not from then on.
func TestCheckExpiresOnTheClock(t *testing.T) {
	clock := testkit.NewManualClock(time.Unix(checkedAt, 0))
	auth := newAuth(t, clock, blobauth.Config{})
	credential := header(t, authorization(t, nostrtest.NewSigner("alice"), nil))
	steps := []struct {
		advance time.Duration
		want    error
	}{
		{0, nil},
		{594 * time.Second, nil},
		{time.Second, blobauth.Expired},
		{time.Hour, blobauth.Expired},
	}
	for _, step := range steps {
		clock.Advance(step.advance)
		if _, err := auth.Check(credential, uploadPhoto); !errors.Is(err, step.want) {
			t.Errorf("Check at %v: got %v, want %v", clock.Now().Unix()-checkedAt, err, step.want)
		}
	}
}

func TestNewRefuses(t *testing.T) {
	now := func() time.Time { return time.Unix(checkedAt, 0) }
	tests := []struct {
		name   string
		config blobauth.Config
	}{
		{"no servers", blobauth.Config{MaxLife: maxLife}},
		{"an empty server name", blobauth.Config{Servers: []string{server, ""}, MaxLife: maxLife}},
		{"a server name with a scheme", blobauth.Config{Servers: []string{"https://" + server}, MaxLife: maxLife}},
		{"a server name with a port", blobauth.Config{Servers: []string{server + ":8443"}, MaxLife: maxLife}},
		{"a server name with a space", blobauth.Config{Servers: []string{"media example.com"}, MaxLife: maxLife}},
		{"no longest life", blobauth.Config{Servers: []string{server}}},
		{"a longest life below zero", blobauth.Config{Servers: []string{server}, MaxLife: -time.Second}},
		{"a clock ahead below zero", blobauth.Config{Servers: []string{server}, MaxLife: maxLife,
			ClockAhead: -time.Second}},
		{"a longest life and clock ahead past the longest duration", blobauth.Config{Servers: []string{server},
			MaxLife: maxLife, ClockAhead: time.Duration(math.MaxInt64)}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			test.config.Uploaders = blobauth.Anyone()
			if _, err := blobauth.New(test.config, now); !errors.Is(err, blobauth.ErrConfig) {
				t.Errorf("New: got %v, want ErrConfig", err)
			}
		})
	}
}
