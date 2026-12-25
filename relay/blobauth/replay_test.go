package blobauth_test

import (
	"errors"
	"strconv"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// One authorization is accepted once: Accept remembers it until it expires, and refuses it, as Check does, from
// then on; Check remembers nothing, so a preflight's authorization passes its upload too.
func TestAcceptRefusesAReplay(t *testing.T) {
	alice := nostrtest.NewSigner("alice")
	credential := header(t, authorization(t, alice, nil))
	another := header(t, authorization(t, alice, func(e *nostr.Event) { e.Content = "Upload it again" }))
	type call struct {
		accept bool
		header string
		want   error
	}
	tests := []struct {
		name  string
		calls []call
	}{
		{"a second Accept", []call{{true, credential, nil}, {true, credential, blobauth.Replayed}}},
		{"a Check after Accept", []call{{true, credential, nil}, {false, credential, blobauth.Replayed}}},
		{"Checks before Accept", []call{{false, credential, nil}, {false, credential, nil}, {true, credential, nil}}},
		{"another authorization for the same blob", []call{{true, credential, nil}, {true, another, nil}}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			auth := newAuth(t, testkit.NewManualClock(time.Unix(checkedAt, 0)), blobauth.Config{})
			for index, call := range test.calls {
				use := auth.Check
				if call.accept {
					use = auth.Accept
				}
				if _, err := use(call.header, uploadPhoto); !errors.Is(err, call.want) {
					t.Errorf("call %d: got %v, want %v", index, err, call.want)
				}
			}
		})
	}
}

// An authorization may name several blobs with its x tags, and is then good for each of them (BUD-11): Accept takes
// it once for each blob it names, and refuses it again only for a blob it took it for.
func TestAcceptTakesAnAuthorizationOnceForEachBlobItNames(t *testing.T) {
	other := hashOf("another photo")
	uploadOther := blobauth.Request{Verb: blobauth.VerbUpload, Hash: other}
	credential := header(t, authorization(t, nostrtest.NewSigner("alice"), withTag("x", photo, other)))
	testkit.CheckSeeds(t, "FuzzCheck", []byte(credential))
	auth := newAuth(t, testkit.NewManualClock(time.Unix(checkedAt, 0)), blobauth.Config{})
	steps := []struct {
		name    string
		accept  bool
		request blobauth.Request
		want    error
	}{
		{"the first blob's upload", true, uploadPhoto, nil},
		{"the second blob's preflight", false, uploadOther, nil},
		{"the second blob's upload", true, uploadOther, nil},
		{"the first blob's upload again", true, uploadPhoto, blobauth.Replayed},
		{"the second blob's upload again", true, uploadOther, blobauth.Replayed},
		{"the second blob's preflight again", false, uploadOther, blobauth.Replayed},
	}
	for _, step := range steps {
		use := auth.Check
		if step.accept {
			use = auth.Accept
		}
		if _, err := use(credential, step.request); !errors.Is(err, step.want) {
			t.Errorf("%s: got %v, want %v", step.name, err, step.want)
		}
	}
}

// An authorization Accept refuses isn't remembered: the same one, for the request it names, passes after.
func TestAcceptRemembersOnlyWhatItAccepts(t *testing.T) {
	auth := newAuth(t, testkit.NewManualClock(time.Unix(checkedAt, 0)), blobauth.Config{})
	credential := header(t, authorization(t, nostrtest.NewSigner("alice"), nil))
	other := blobauth.Request{Verb: blobauth.VerbUpload, Hash: hashOf("another photo")}
	if _, err := auth.Accept(credential, other); !errors.Is(err, blobauth.WrongBlob) {
		t.Fatalf("Accept for another blob: got %v, want WrongBlob", err)
	}
	if _, err := auth.Accept(credential, uploadPhoto); err != nil {
		t.Errorf("Accept for its blob: got %v, want it to pass", err)
	}
}

// The memory holds at most MaxRemembered authorizations. When it's full of ones that haven't expired, Accept still
// takes a new one, and forgets the one that expires soonest, whenever it was accepted, so no one's requests wait on
// room; each frees its room once it expires.
func TestAcceptMemoryIsBounded(t *testing.T) {
	clock := testkit.NewManualClock(time.Unix(checkedAt, 0))
	auth := newAuth(t, clock, blobauth.Config{MaxRemembered: 2})
	alice := nostrtest.NewSigner("alice")
	expiringIn := func(seconds int, content string) string {
		return header(t, authorization(t, alice, func(e *nostr.Event) {
			e.Content = content
			withTag("expiration", strconv.Itoa(checkedAt+seconds))(e)
		}))
	}
	// The first accepted expires last, so forgetting the soonest to expire differs from forgetting the oldest.
	long, short := expiringIn(300, "long"), expiringIn(60, "short")
	middle, fourth := expiringIn(120, "middle"), expiringIn(300, "fourth")
	steps := []struct {
		advance time.Duration
		header  string
		want    error
	}{
		{0, long, nil},
		{0, short, nil},
		{0, middle, nil}, // the memory is full: it forgets the short one, the soonest to expire, not the long one
		{0, long, blobauth.Replayed},
		{0, middle, blobauth.Replayed},
		{0, short, nil}, // forgotten, the short one passes again, and the middle one, now the soonest, is forgotten
		{0, long, blobauth.Replayed},
		{60 * time.Second, fourth, nil}, // the short one has expired, so its room is free and nothing is forgotten
		{0, long, blobauth.Replayed},
		{0, fourth, blobauth.Replayed},
	}
	for index, step := range steps {
		clock.Advance(step.advance)
		if _, err := auth.Accept(step.header, uploadPhoto); !errors.Is(err, step.want) {
			t.Errorf("step %d: got %v, want %v", index, err, step.want)
		}
	}
}

// Of several requests that carry one authorization at once, one passes.
func TestAcceptPassesOneOfConcurrentReplays(t *testing.T) {
	auth := newAuth(t, testkit.NewManualClock(time.Unix(checkedAt, 0)), blobauth.Config{})
	credential := header(t, authorization(t, nostrtest.NewSigner("alice"), nil))
	const requests = 8
	results := make(chan error, requests)
	var started sync.WaitGroup
	for range requests {
		started.Go(func() {
			_, err := auth.Accept(credential, uploadPhoto)
			results <- err
		})
	}
	started.Wait()
	close(results)
	passed := 0
	for err := range results {
		switch {
		case err == nil:
			passed++
		case !errors.Is(err, blobauth.Replayed):
			t.Errorf("Accept: got %v, want nil or Replayed", err)
		}
	}
	if passed != 1 {
		t.Errorf("%d of %d requests passed; want 1", passed, requests)
	}
}

func TestNewRefusesMemoryBelowZero(t *testing.T) {
	config := blobauth.Config{Servers: []string{server}, MaxLife: maxLife, MaxRemembered: -1,
		Uploaders: blobauth.Anyone()}
	if _, err := blobauth.New(config, func() time.Time { return time.Unix(checkedAt, 0) }); !errors.Is(err,
		blobauth.ErrConfig) {
		t.Errorf("New: got %v, want ErrConfig", err)
	}
}
