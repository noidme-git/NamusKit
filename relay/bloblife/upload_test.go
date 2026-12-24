package bloblife_test

import (
	"errors"
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
)

// TestASecondUploadAddsItsUploaderToTheOwners: a hash the server holds is stored once, whoever uploads it; each new
// uploader becomes one of its owners, and the descriptor stays the first upload's.
func TestASecondUploadAddsItsUploaderToTheOwners(t *testing.T) {
	life, clock := lifecycle(t, sealedOptions())
	first := upload(t, life, bob, photo, bloblife.Record{})
	if !slices.Equal(first.Owners, []string{bob}) || !first.Stored.Equal(start) || first.Blob != photo {
		t.Fatalf("first upload: %+v; want bob the only owner, stored at %v", first, start)
	}
	clock.Advance(time.Hour)
	second := upload(t, life, alice, photo, first)
	if want := sortedKeys(alice, bob); !slices.Equal(second.Owners, want) {
		t.Fatalf("owners after alice's upload: %v; want %v", second.Owners, want)
	}
	if !second.Stored.Equal(start) {
		t.Fatalf("stored %v after a second upload; want the first's, %v", second.Stored, start)
	}
	if !slices.Equal(first.Owners, []string{bob}) {
		t.Fatalf("the first record changed to %v: Upload must return a new record", first.Owners)
	}
	again := upload(t, life, bob, photo, second)
	if !slices.Equal(again.Owners, second.Owners) {
		t.Fatalf("owners after bob's upload again: %v; want them unchanged, %v", again.Owners, second.Owners)
	}
	want := bloblife.Descriptor{URL: "https://blobs.example/" + photo.Hash + ".jpg", SHA256: photo.Hash,
		Size: photo.Size, Type: "image/jpeg", Uploaded: start.Unix()}
	if got := again.Descriptor("https://blobs.example"); got != want {
		t.Fatalf("descriptor %+v; want %+v", got, want)
	}
}

// TestADescriptorsURLNamesTheBlobByItsHash: the URL is the server's, then the hash, then the extension of a type a
// client opens by it; a sealed blob's has none.
func TestADescriptorsURLNamesTheBlobByItsHash(t *testing.T) {
	life, _ := lifecycle(t, sealedOptions())
	png := photo
	png.Type = "image/png"
	tests := []struct {
		name, server string
		blob         bloblife.Record
		want         string
	}{
		{"a JPEG", "https://blobs.example", upload(t, life, bob, photo, bloblife.Record{}),
			"https://blobs.example/" + photo.Hash + ".jpg"},
		{"a PNG, on a server given with a slash", "https://blobs.example/", upload(t, life, bob, png, bloblife.Record{}),
			"https://blobs.example/" + photo.Hash + ".png"},
		{"sealed bytes", "https://blobs.example", upload(t, life, bob, sealed, bloblife.Record{}),
			"https://blobs.example/" + sealed.Hash},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if got := tc.blob.Descriptor(tc.server).URL; got != tc.want {
				t.Fatalf("URL %q; want %q", got, tc.want)
			}
		})
	}
}

// TestABannedHashIsRefused: a hash the ban list bans at now is refused, new or known, with the reason a server
// answers 403 with; a lifted or lapsed ban, or a ban of another hash, refuses nothing.
func TestABannedHashIsRefused(t *testing.T) {
	ban := bans.Entry{Subject: bans.Hash, Value: photo.Hash, Why: "safety.match", Ticket: "T-1", At: start.Add(-time.Hour)}
	lifted := ban
	lifted.Lift, lifted.Why, lifted.At = true, "appeal.upheld", start.Add(-time.Minute)
	lapsed := ban
	lapsed.Until = start
	other := ban
	other.Value = sealed.Hash
	tests := []struct {
		name    string
		entries []bans.Entry
		refused bool
	}{
		{"a ban of the hash", []bans.Entry{ban}, true},
		{"a ban lifted", []bans.Entry{ban, lifted}, false},
		{"a ban that lapsed at now", []bans.Entry{lapsed}, false},
		{"a ban of another hash", []bans.Entry{other}, false},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			options := sealedOptions()
			options.Bans = banList(t, tc.entries...)
			life, _ := lifecycle(t, options)
			for _, known := range []bloblife.Record{{}, heldBy(t, bob, photo)} {
				record, err := life.Upload(alice, photo, known)
				if !tc.refused {
					if err != nil {
						t.Fatalf("Upload: %v; want it taken", err)
					}
					continue
				}
				if !errors.Is(err, bloblife.Banned) {
					t.Fatalf("Upload: %v, %+v; want %v", err, record, bloblife.Banned)
				}
				if record.Blob.Hash != "" {
					t.Fatalf("Upload refused with a record, %+v; want none", record)
				}
				if header := err.Error(); !strings.HasSuffix(header, " [blob.banned]") || strings.Contains(header, photo.Hash) {
					t.Fatalf("X-Reason %q; want words and [blob.banned], and never the hash", header)
				}
			}
		})
	}
}

// TestABannedKeyIsRefused: a key the ban list bans at now is refused everywhere, so its upload is refused with
// BannedKey, of a new blob or a known one, one it owns among them, and no record comes back; a lifted ban, or a ban of
// another key, refuses nothing.
func TestABannedKeyIsRefused(t *testing.T) {
	ban := bans.Entry{Subject: bans.Key, Value: alice, Why: "spam.uploads", Ticket: "T-6", At: start.Add(-time.Hour)}
	lifted := ban
	lifted.Lift, lifted.Why, lifted.At = true, "appeal.upheld", start.Add(-time.Minute)
	other := ban
	other.Value = carol
	tests := []struct {
		name    string
		entries []bans.Entry
		refused bool
	}{
		{"a ban of the key", []bans.Entry{ban}, true},
		{"a ban lifted", []bans.Entry{ban, lifted}, false},
		{"a ban of another key", []bans.Entry{other}, false},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			options := sealedOptions()
			options.Bans = banList(t, tc.entries...)
			life, _ := lifecycle(t, options)
			for _, known := range []bloblife.Record{{}, heldBy(t, bob, photo), heldBy(t, alice, photo)} {
				record, err := life.Upload(alice, photo, known)
				switch {
				case !tc.refused && err != nil:
					t.Fatalf("Upload: %v; want it taken", err)
				case tc.refused && (!errors.Is(err, bloblife.BannedKey) || record.Blob.Hash != ""):
					t.Fatalf("Upload: %v, %+v; want %v and no record", err, record, bloblife.BannedKey)
				case tc.refused && strings.Contains(err.Error(), alice):
					t.Fatalf("X-Reason %q names the key", err.Error())
				}
			}
		})
	}
}

// heldBy is the record of blob a server took from owner, on a lifecycle of its own.
func heldBy(t *testing.T, owner string, blob contract.BlobRef) bloblife.Record {
	t.Helper()
	life, _ := lifecycle(t, sealedOptions())
	return upload(t, life, owner, blob, bloblife.Record{})
}

// sortedKeys is keys in order, as a record keeps its owners.
func sortedKeys(keys ...string) []string {
	return slices.Sorted(slices.Values(keys))
}

// TestABlobsOwnersAreBounded: once a blob has as many owners as the policy keeps, a new uploader is refused with
// OwnersFull, so keys made by the thousand can't grow one record without end; an owner uploading again is taken. A
// policy that gives no bound keeps DefaultMaxOwners.
func TestABlobsOwnersAreBounded(t *testing.T) {
	options := sealedOptions()
	options.Policy.MaxOwners = 2
	life, _ := lifecycle(t, options)
	full := upload(t, life, alice, photo, upload(t, life, bob, photo, bloblife.Record{}))
	if record, err := life.Upload(carol, photo, full); !errors.Is(err, bloblife.OwnersFull) || record.Blob.Hash != "" {
		t.Fatalf("a third owner of two: %v, %+v; want %v and no record", err, record, bloblife.OwnersFull)
	}
	if again := upload(t, life, bob, photo, full); !slices.Equal(again.Owners, full.Owners) {
		t.Fatalf("an owner uploading again: owners %v; want %v", again.Owners, full.Owners)
	}

	life, _ = lifecycle(t, sealedOptions())
	record := bloblife.Record{}
	for index := range bloblife.DefaultMaxOwners {
		record = upload(t, life, fmt.Sprintf("%064x", index+1), photo, record)
	}
	if _, err := life.Upload(alice, photo, record); !errors.Is(err, bloblife.OwnersFull) {
		t.Fatalf("owner %d by default: %v; want %v", bloblife.DefaultMaxOwners+1, err, bloblife.OwnersFull)
	}
}

// TestAnUploadTheServerGotWrongIsRefused: an uploader or a hash that isn't 64 lowercase hex digits, a size below
// zero, no type, or a known record of another blob is the server's fault: Upload refuses it with ErrInput and makes
// no record, so every record names a blob and keys a ticket can name.
func TestAnUploadTheServerGotWrongIsRefused(t *testing.T) {
	life, _ := lifecycle(t, sealedOptions())
	known := upload(t, life, bob, sealed, bloblife.Record{})
	withBlob := func(change func(*contract.BlobRef)) contract.BlobRef {
		blob := photo
		change(&blob)
		return blob
	}
	tests := []struct {
		name     string
		uploader string
		blob     contract.BlobRef
		known    bloblife.Record
	}{
		{"an uploader in capitals", strings.ToUpper(alice), photo, bloblife.Record{}},
		{"an uploader too short", alice[:63], photo, bloblife.Record{}},
		{"a hash in capitals", alice, withBlob(func(b *contract.BlobRef) { b.Hash = strings.ToUpper(b.Hash) }),
			bloblife.Record{}},
		{"no hash", alice, withBlob(func(b *contract.BlobRef) { b.Hash = "" }), bloblife.Record{}},
		{"a size below zero", alice, withBlob(func(b *contract.BlobRef) { b.Size = -1 }), bloblife.Record{}},
		{"no type", alice, withBlob(func(b *contract.BlobRef) { b.Type = "" }), bloblife.Record{}},
		{"a known record of another blob", alice, photo, known},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			record, err := life.Upload(tc.uploader, tc.blob, tc.known)
			if !errors.Is(err, bloblife.ErrInput) || record.Blob.Hash != "" {
				t.Fatalf("Upload: %v, %+v; want %v and no record", err, record, bloblife.ErrInput)
			}
		})
	}
}

// TestNewRefusesOptionsThatBreakTheirRules: no ban list, no clock, or a bound below zero is refused with ErrOptions.
func TestNewRefusesOptionsThatBreakTheirRules(t *testing.T) {
	valid := func() bloblife.Options {
		options := sealedOptions()
		options.Bans, options.Now = noBans, time.Now
		return options
	}
	tests := []struct {
		name   string
		change func(*bloblife.Options)
	}{
		{"no ban list", func(o *bloblife.Options) { o.Bans = nil }},
		{"no clock", func(o *bloblife.Options) { o.Now = nil }},
		{"owners below zero", func(o *bloblife.Options) { o.Policy.MaxOwners = -1 }},
	}
	if _, err := bloblife.New(valid()); err != nil {
		t.Fatalf("New on valid options: %v", err)
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			options := valid()
			tc.change(&options)
			if life, err := bloblife.New(options); !errors.Is(err, bloblife.ErrOptions) || life != nil {
				t.Fatalf("New: %v; want %v and no Lifecycle", err, bloblife.ErrOptions)
			}
		})
	}
}
