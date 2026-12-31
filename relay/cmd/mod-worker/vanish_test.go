package main

import (
	"context"
	"slices"
	"testing"

	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/nostr/nostrtest"
)

// vanishRequest is a request to vanish (NIP-62) signed by signer, dated when the tests' clocks start, naming relay.
func vanishRequest(t *testing.T, signer nostrtest.Signer, relay string) nostr.Event {
	t.Helper()
	request, err := signer.Sign(context.Background(), nostr.Event{CreatedAt: start.Unix(), Kind: 62,
		Tags: [][]string{{"relay", relay}}})
	if err != nil {
		t.Fatal(err)
	}
	return request
}

// rightsCaseOf is the data-rights case r's case journal holds about key, as a request to vanish opens one.
func rightsCaseOf(t *testing.T, r *running, key string) (casejournal.CaseFile, bool) {
	t.Helper()
	for _, file := range r.opened.book.Query(casejournal.Query{Owner: key}) {
		if file.Case.Kind == cases.Rights {
			return file, true
		}
	}
	return casejournal.CaseFile{}, false
}

// TestARequestToVanishTheRelayTakesIsCarriedOut: a request to vanish the relay takes is followed and carried out by
// the worker's rights: what the open case about the key holds of it is sealed for the case first, then the key's
// events and the gift wraps to it, up to the request, are deleted from the relay's store, and the request's case is
// decided.
func TestARequestToVanishTheRelayTakesIsCarriedOut(t *testing.T) {
	r := openTestWorker(t)
	vanisher := nostrtest.NewSigner("vanisher")
	r.source.Store(signed(t, vanisher, nostr.Event{Kind: 1, Content: "a note"}, 0))
	kept := openCase(t, r, report(t, r, "report-about-the-key", cases.Subject{Type: cases.SubjectKey,
		Value: vanisher.PublicKey()}), cases.Acknowledged)
	r.start()
	r.source.Publish(vanishRequest(t, vanisher, "ALL_RELAYS"))
	r.tally.waitFor(t, "vanishes.carried", 1)
	r.stop()

	request, found := rightsCaseOf(t, r, vanisher.PublicKey())
	if !found || request.Case.State() != cases.Decided {
		t.Errorf("the request's case: found %t, standing %s; want it decided", found, request.Case.State())
	}
	if put := lastPut(t, r, kept.Number); put.Kind != eventsMaterial {
		t.Errorf("the kept case's newest evidence is of kind %q, want what it holds of the key, sealed", put.Kind)
	}
	until := start.Unix()
	deletes := r.store.deletes()
	byKey := slices.ContainsFunc(deletes, func(f nostr.Filter) bool {
		return slices.Equal(f.Authors, []string{vanisher.PublicKey()}) && f.Until != nil && *f.Until == until
	})
	wrapsToKey := slices.ContainsFunc(deletes, func(f nostr.Filter) bool {
		return slices.Equal(f.Tags["p"], []string{vanisher.PublicKey()}) && f.Until != nil && *f.Until == until
	})
	if !byKey || !wrapsToKey {
		t.Errorf("the relay's store deleted by %+v; want the key's events and the wraps to it, up to the request",
			deletes)
	}
}

// TestARequestToVanishIsCountedByHowItEnds: a request the worker takes is counted carried, once carried out, as when
// taken again; refused, for one its plan refuses, as one for another relay or one its key didn't sign, which opens
// and deletes nothing; and stuck, for one the worker can't carry out yet, as on an instance whose write policy's hold
// store, or whose blob server's owner records, it can't read, which leaves the request's case open, for staff to see,
// and deletes nothing.
func TestARequestToVanishIsCountedByHowItEnds(t *testing.T) {
	vanisher := nostrtest.NewSigner("vanisher")
	unsigned := vanishRequest(t, vanisher, "ALL_RELAYS")
	unsigned.Sig = unsigned.Sig[:len(unsigned.Sig)-2] + "00"
	tests := []struct {
		name     string
		edits    []edit
		requests []nostr.Event
		count    string
		taken    int
		opened   bool // whether the request's case is opened, and stands acknowledged
	}{
		{"carried out, then taken again", nil, []nostr.Event{vanishRequest(t, vanisher, "ALL_RELAYS"),
			vanishRequest(t, vanisher, "ALL_RELAYS")}, "vanishes.carried", 2, false},
		{"for another relay", nil, []nostr.Event{vanishRequest(t, vanisher, "wss://relay.example.net")},
			"vanishes.refused", 1, false},
		{"not signed by its key", nil, []nostr.Event{unsigned}, "vanishes.refused", 1, false},
		{"needing the hold store", []edit{withPolicy()}, []nostr.Event{vanishRequest(t, vanisher, "ALL_RELAYS")},
			"vanishes.stuck", 1, true},
		{"needing the blobs' owners", []edit{withBlobs()}, []nostr.Event{vanishRequest(t, vanisher, "ALL_RELAYS")},
			"vanishes.stuck", 1, true},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			r := openTestWorker(t, tc.edits...)
			openCase(t, r, report(t, r, "report-about-the-key", cases.Subject{Type: cases.SubjectKey,
				Value: vanisher.PublicKey()}), cases.Acknowledged)
			for _, request := range tc.requests {
				if err := r.opened.takeVanish(t.Context(), request); err != nil {
					t.Fatalf("takeVanish: %v", err)
				}
			}
			if got := r.tally.of(tc.count); got != tc.taken {
				t.Errorf("%s: %d, want %d", tc.count, got, tc.taken)
			}
			request, found := rightsCaseOf(t, r, vanisher.PublicKey())
			if tc.opened && (!found || request.Case.State() != cases.Acknowledged) {
				t.Errorf("the request's case: found %t, standing %s; want it acknowledged, for staff to see",
					found, request.Case.State())
			}
			if tc.count != "vanishes.carried" && len(r.store.deletes()) != 0 {
				t.Errorf("the relay's store deleted by %+v, want nothing", r.store.deletes())
			}
		})
	}
}
