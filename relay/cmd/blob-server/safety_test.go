package main

import (
	"errors"
	"net/http"
	"sync"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
)

// TestServesAPublicImageOnlyOnceClean: a new public image is pending, and GET answers 404 until the classifier finds
// it clean; one flagged or blocked is never served, and the moderators get a ticket draft about it.
func TestServesAPublicImageOnlyOnceClean(t *testing.T) {
	tests := []struct {
		name    string
		verdict contract.SafetyVerdict
		status  int
		drafts  int
	}{
		{"clean", contract.SafetyVerdict{State: contract.SafetyClean}, http.StatusOK, 0},
		{"flagged", contract.SafetyVerdict{State: contract.SafetyFlagged, Label: "nudity"}, http.StatusNotFound, 1},
		{"blocked", contract.SafetyVerdict{State: contract.SafetyBlocked, Label: "violence"}, http.StatusNotFound, 1},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			f := newFixture(t, publicImages())
			sp := f.only()
			answer := make(chan struct{})
			var once sync.Once
			release := func() { once.Do(func() { close(answer) }) }
			sp.classifier.Answer = func(contract.BlobRef) (contract.SafetyVerdict, error) {
				<-answer
				return tc.verdict, nil
			}
			f.start()
			t.Cleanup(release)
			data := photo(t, 7)
			if got := f.upload(alice, data); got.StatusCode != http.StatusCreated {
				t.Fatalf("upload answered %d, want 201", got.StatusCode)
			}
			get := request(http.MethodGet, "/"+hashOf(data)+".jpg", nil)
			if got := f.do(get); got.StatusCode != http.StatusNotFound {
				t.Fatalf("a pending blob answered %d, want 404", got.StatusCode)
			}
			release()
			sp.site.safety.wait()
			if got := f.do(request(http.MethodGet, "/"+hashOf(data)+".jpg", nil)); got.StatusCode != tc.status {
				t.Errorf("a %s blob answered %d, want %d", tc.name, got.StatusCode, tc.status)
			}
			entries, err := sp.drafts.List()
			if err != nil {
				t.Fatal(err)
			}
			if len(entries) != tc.drafts {
				t.Errorf("%d drafts, want %d", len(entries), tc.drafts)
			}
		})
	}
}

// TestChecksAgainAfterNoVerdict: a check that reaches no verdict keeps the blob pending and unserved, and the server
// asks again once the blob's wait passes on the clock.
func TestChecksAgainAfterNoVerdict(t *testing.T) {
	f := newFixture(t, publicImages())
	sp := f.only()
	calls := 0
	sp.classifier.Answer = func(contract.BlobRef) (contract.SafetyVerdict, error) {
		calls++
		if calls == 1 {
			return contract.SafetyVerdict{}, errors.New("the classifier's service is down")
		}
		return contract.SafetyVerdict{State: contract.SafetyClean}, nil
	}
	f.start()
	data := photo(t, 8)
	if got := f.upload(alice, data); got.StatusCode != http.StatusCreated {
		t.Fatalf("upload answered %d, want 201", got.StatusCode)
	}
	if wait := f.clock.waitFor(t); wait != time.Minute {
		t.Fatalf("the check waits %v, want the profile's first retry, a minute", wait)
	}
	if got := f.do(request(http.MethodGet, "/"+hashOf(data)+".jpg", nil)); got.StatusCode != http.StatusNotFound {
		t.Fatalf("a blob still pending answered %d, want 404", got.StatusCode)
	}
	f.clock.Advance(time.Minute)
	sp.site.safety.wait()
	if got := f.do(request(http.MethodGet, "/"+hashOf(data)+".jpg", nil)); got.StatusCode != http.StatusOK {
		t.Errorf("a blob found clean on the second try answered %d, want 200", got.StatusCode)
	}
	if calls != 2 {
		t.Errorf("the classifier was asked %d times, want 2", calls)
	}
}

// TestChecksTheBlobsPendingAtStart: a blob pending when the server starts, as one whose check a restart cut short,
// is checked once the server runs.
func TestChecksTheBlobsPendingAtStart(t *testing.T) {
	f := newFixture(t, publicImages())
	sp := f.only()
	hash := sp.hold(t, photo(t, 9), "image/jpeg", alice.PublicKey(), func(r *bloblife.Record) {
		r.Safety = contract.SafetyPending
	})
	f.start()
	sp.site.safety.wait()
	if got := sp.index.Record(hash).Safety; got != contract.SafetyClean {
		t.Errorf("the blob pending at start is %v, want clean", got)
	}
}
