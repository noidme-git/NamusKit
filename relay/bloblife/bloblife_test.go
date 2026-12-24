package bloblife_test

import (
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// The keys that upload in the tests.
var (
	alice = nostrtest.NewSigner("alice").PublicKey()
	bob   = nostrtest.NewSigner("bob").PublicKey()
	carol = nostrtest.NewSigner("carol").PublicKey()
)

// The blobs the tests upload, made up for them: a photo and a sealed chunk.
var (
	photo  = contract.BlobRef{Hash: strings.Repeat("ab", 32), Type: "image/jpeg", Size: 120_000}
	sealed = contract.BlobRef{Hash: strings.Repeat("cd", 32), Type: "application/octet-stream", Size: 4 << 20}
)

// start is when every test's clock starts.
var start = time.Date(2026, 12, 24, 10, 0, 0, 0, time.UTC)

// noBans is a ban list with no entries.
func noBans() *bans.List {
	return bans.Parse(nil)
}

// banList builds a ban list of entries, as its file would hold them.
func banList(t *testing.T, entries ...bans.Entry) func() *bans.List {
	t.Helper()
	lines, err := bans.Parse(nil).Append(entries...)
	if err != nil {
		t.Fatalf("Append: %v", err)
	}
	list := bans.Parse(lines)
	return func() *bans.List { return list }
}

// lifecycle makes a Lifecycle on options, with a manual clock at start and no bans unless options give them.
func lifecycle(t *testing.T, options bloblife.Options) (*bloblife.Lifecycle, *testkit.ManualClock) {
	t.Helper()
	clock := testkit.NewManualClock(start)
	options.Now = clock.Now
	if options.Bans == nil {
		options.Bans = noBans
	}
	life, err := bloblife.New(options)
	if err != nil {
		t.Fatalf("New: %v", err)
	}
	return life, clock
}

// sealedOptions are a namespace's for sealed blobs: no classifier, so every blob is served at once.
func sealedOptions() bloblife.Options {
	return bloblife.Options{Policy: bloblife.Policy{ServePending: true}}
}

// upload uploads blob as uploader to life, with known the record the server holds, and fails the test on a refusal.
func upload(t *testing.T, life *bloblife.Lifecycle, uploader string, blob contract.BlobRef,
	known bloblife.Record) bloblife.Record {
	t.Helper()
	record, err := life.Upload(uploader, blob, known)
	if err != nil {
		t.Fatalf("Upload: %v", err)
	}
	return record
}
