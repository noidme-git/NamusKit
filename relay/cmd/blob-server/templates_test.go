package main

import (
	"bytes"
	"net/http"
	"reflect"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
)

// The profiles the kit gives to start a namespace from, beside the server that reads them.
const sealedTransitTemplate = "../../templates/blob/sealed-transit.json"

// TestTheSealedTransitTemplate: the template for sealed bytes in transit reads as this profile, and the server runs
// it. It takes application/octet-stream in chunks of up to 4 MiB from any key, unread: no decode, no metadata rule,
// no safety check, so it serves each blob at once; it deletes each two days after its upload; and each network has
// a daily allowance and uploads at once, a home's /64 and a site's /48, since the keys are made for one file each.
// An authorization may last 15 minutes, as clients give a chunk's upload time to its expiry.
func TestTheSealedTransitTemplate(t *testing.T) {
	got, err := readProfile(sealedTransitTemplate)
	if err != nil {
		t.Fatalf("refused: %v", err)
	}
	want := profile{
		V:         1,
		Rules:     blob.Rules{Types: []blob.Type{blob.Sealed}, MaxBytes: 4 << 20, Metadata: blob.IgnoreMetadata},
		Safety:    safetyProfile{ServePending: true},
		Retention: retentionProfile{Lifetime: config.Duration(48 * time.Hour)},
		Uploaders: uploadersAnyone,
		Auth:      authProfile{MaxLife: config.Duration(15 * time.Minute), ClockAhead: config.Duration(time.Minute)},
		Quota: quotaProfile{Allowances: []allowanceProfile{
			{Scope: ratelimit.ScopeNetwork64, BytesPerDay: 1 << 30, BlobsPerDay: 2048, AtOnce: 8},
			{Scope: ratelimit.ScopeNetwork48, BytesPerDay: 4 << 30, BlobsPerDay: 8192, AtOnce: 32},
		}, MaxStoredBytes: 16 << 30},
		Sweep: sweepProfile{Every: config.Duration(time.Hour)},
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("the template reads as\n%+v\nwant\n%+v", got, want)
	}

	f := newFixture(t, got)
	chunk := bytes.Repeat([]byte{0xa5}, 4<<20)
	if answer := f.upload(alice, chunk); answer.StatusCode != http.StatusCreated {
		t.Fatalf("a 4 MiB chunk answered %d (%q), want 201", answer.StatusCode, answer.Header.Get("X-Reason"))
	}
	served := f.do(request(http.MethodGet, "/"+hashOf(chunk), nil))
	if served.StatusCode != http.StatusOK || served.Header.Get("Content-Type") != string(blob.Sealed) {
		t.Errorf("the chunk is served with %d and %q, want 200 and %s at once", served.StatusCode,
			served.Header.Get("Content-Type"), blob.Sealed)
	}
	wantRefusal(t, f.upload(bob, append(chunk, 0)), http.StatusRequestEntityTooLarge, nostr.CodeInvalid, "blob.size")
}
