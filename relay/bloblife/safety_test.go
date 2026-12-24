package bloblife_test

import (
	"context"
	"errors"
	"reflect"
	"slices"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
)

// publicOptions are a namespace's for public images: classifier checks each new blob, and nothing is served before
// it's found clean.
func publicOptions(classifier contract.Classifier) bloblife.Options {
	return bloblife.Options{Policy: bloblife.Policy{DefaultClass: "review"}, Classifier: classifier}
}

// answers is a classifier that gives verdict for every blob.
func answers(verdict contract.SafetyVerdict) *contracttest.Classifier {
	return &contracttest.Classifier{Answer: func(contract.BlobRef) (contract.SafetyVerdict, error) {
		return verdict, nil
	}}
}

// check runs life's check on record and fails the test on an error.
func check(t *testing.T, life *bloblife.Lifecycle, record bloblife.Record) (bloblife.Record, bloblife.Effects) {
	t.Helper()
	checked, effects, err := life.Check(context.Background(), record)
	if err != nil {
		t.Fatalf("Check: %v", err)
	}
	return checked, effects
}

// TestEachVerdictMovesAPendingBlob: a new blob waits, pending and served to no one, for its check, which is due at
// once; the classifier's verdict moves it to clean, which is served, or to flagged or blocked, which are quarantined
// and served to no one. A check done isn't due again.
func TestEachVerdictMovesAPendingBlob(t *testing.T) {
	tests := []struct {
		name        string
		verdict     contract.SafetyVerdict
		quarantined bool
		served      bool
	}{
		{"clean", contract.SafetyVerdict{State: contract.SafetyClean}, false, true},
		{"flagged", contract.SafetyVerdict{State: contract.SafetyFlagged, Label: "nudity"}, true, false},
		{"blocked", contract.SafetyVerdict{State: contract.SafetyBlocked, Label: "abuse.match"}, true, false},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			classifier := answers(tc.verdict)
			life, _ := lifecycle(t, publicOptions(classifier))
			pending := upload(t, life, bob, photo, bloblife.Record{})
			if pending.Safety != contract.SafetyPending || life.Serves(pending) || !life.Due(pending) {
				t.Fatalf("a new blob: %v, served %t, due %t; want pending, not served, due", pending.Safety,
					life.Serves(pending), life.Due(pending))
			}
			checked, _ := check(t, life, pending)
			if checked.Safety != tc.verdict.State || checked.Label != tc.verdict.Label {
				t.Fatalf("after the check: %v %q; want %v %q", checked.Safety, checked.Label, tc.verdict.State,
					tc.verdict.Label)
			}
			if checked.Quarantined != tc.quarantined || life.Serves(checked) != tc.served {
				t.Fatalf("after the check: quarantined %t, served %t; want %t, %t", checked.Quarantined,
					life.Serves(checked), tc.quarantined, tc.served)
			}
			if life.Due(checked) {
				t.Fatalf("a %s blob is due for another check", checked.Safety)
			}
			if again, _ := check(t, life, checked); len(classifier.Checked()) != 1 || again.Safety != checked.Safety {
				t.Fatalf("a check not due asked the classifier %d times, and left %v; want once, and %v",
					len(classifier.Checked()), again.Safety, checked.Safety)
			}
			if got := classifier.Checked(); !slices.Equal(got, []contract.BlobRef{photo}) {
				t.Fatalf("the classifier checked %v; want the photo", got)
			}
		})
	}
}

// TestAModeratorDecidesAFlaggedBlob: a flagged blob goes to clean, served again, or to blocked, kept from everyone;
// a moderator decides nothing else.
func TestAModeratorDecidesAFlaggedBlob(t *testing.T) {
	life, _ := lifecycle(t, publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyFlagged, Label: "nudity"})))
	flagged, _ := check(t, life, upload(t, life, bob, photo, bloblife.Record{}))

	clean, err := life.Decide(flagged, contract.SafetyClean)
	if err != nil || clean.Safety != contract.SafetyClean || clean.Quarantined || clean.Label != "" ||
		!life.Serves(clean) {
		t.Fatalf("a flagged blob found clean: %+v, %v; want clean, served, with no label", clean, err)
	}
	blocked, err := life.Decide(flagged, contract.SafetyBlocked)
	if err != nil || blocked.Safety != contract.SafetyBlocked || !blocked.Quarantined || life.Serves(blocked) {
		t.Fatalf("a flagged blob blocked: %+v, %v; want blocked, quarantined, not served", blocked, err)
	}
	if flagged.Safety != contract.SafetyFlagged || !flagged.Quarantined {
		t.Fatalf("Decide changed the record it was given: %+v", flagged)
	}

	tests := []struct {
		name   string
		record bloblife.Record
		to     contract.SafetyState
	}{
		{"a pending blob", upload(t, life, bob, photo, bloblife.Record{}), contract.SafetyClean},
		{"a clean blob", clean, contract.SafetyBlocked},
		{"a blocked blob", blocked, contract.SafetyClean},
		{"a flagged blob to pending", flagged, contract.SafetyPending},
		{"a flagged blob to flagged", flagged, contract.SafetyFlagged},
		{"a flagged blob to a state that isn't one", flagged, contract.SafetyState(9)},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if record, err := life.Decide(tc.record, tc.to); !errors.Is(err, bloblife.ErrDecision) ||
				record.Safety != tc.record.Safety {
				t.Fatalf("Decide: %v, %v; want %v and the record as it was", err, record.Safety, bloblife.ErrDecision)
			}
		})
	}
}

// TestABlockedBlobIsBannedOnTheServer: no one uploads a blocked blob again, before any ban list says so; a flagged
// one gains its uploader as an owner, and stays served to no one.
func TestABlockedBlobIsBannedOnTheServer(t *testing.T) {
	life, _ := lifecycle(t, publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyBlocked})))
	blocked, _ := check(t, life, upload(t, life, bob, photo, bloblife.Record{}))
	if record, err := life.Upload(alice, photo, blocked); !errors.Is(err, bloblife.Banned) || record.Blob.Hash != "" {
		t.Fatalf("an upload of a blocked blob: %v, %+v; want %v and no record", err, record, bloblife.Banned)
	}

	life, _ = lifecycle(t, publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyFlagged})))
	flagged, _ := check(t, life, upload(t, life, bob, photo, bloblife.Record{}))
	again := upload(t, life, alice, photo, flagged)
	if again.Safety != contract.SafetyFlagged || life.Serves(again) || len(again.Owners) != 2 {
		t.Fatalf("an upload of a flagged blob: %+v; want flagged, not served, two owners", again)
	}
}

// TestServePendingServesABlobBeforeItsCheck: a namespace with no classifier, as for sealed bytes, serves a new blob at
// once and never checks it; one with a classifier that serves pending blobs serves a new one until a verdict keeps it
// from everyone.
func TestServePendingServesABlobBeforeItsCheck(t *testing.T) {
	life, _ := lifecycle(t, sealedOptions())
	record := upload(t, life, bob, sealed, bloblife.Record{})
	if !life.Serves(record) || life.Due(record) || record.Safety != contract.SafetyPending {
		t.Fatalf("a sealed blob: %v, served %t, due %t; want pending, served, never due", record.Safety,
			life.Serves(record), life.Due(record))
	}

	options := publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyFlagged}))
	options.Policy.ServePending = true
	life, _ = lifecycle(t, options)
	pending := upload(t, life, bob, photo, bloblife.Record{})
	if !life.Serves(pending) || !life.Due(pending) {
		t.Fatalf("a pending blob where pending blobs are served: served %t, due %t; want both",
			life.Serves(pending), life.Due(pending))
	}
	if flagged, _ := check(t, life, pending); life.Serves(flagged) {
		t.Fatal("a flagged blob is served where pending blobs are")
	}
}

// TestABannedHashIsServedToNoOne: a clean blob whose hash the ban list comes to ban is served to no one, whatever
// its record says.
func TestABannedHashIsServedToNoOne(t *testing.T) {
	list := noBans()
	options := publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyClean}))
	options.Bans = func() *bans.List { return list }
	life, _ := lifecycle(t, options)
	clean, _ := check(t, life, upload(t, life, bob, photo, bloblife.Record{}))
	if !life.Serves(clean) {
		t.Fatal("a clean blob isn't served")
	}
	list = banList(t, bans.Entry{Subject: bans.Hash, Value: photo.Hash, Why: "safety.match", Ticket: "T-2",
		At: start})()
	if life.Serves(clean) {
		t.Fatal("a clean blob whose hash is banned is served")
	}
}

// TestNewRefusesANamespaceThatCouldNeverServe: with no classifier, nothing is ever found clean, so a namespace that
// serves no pending blob must have one.
func TestNewRefusesANamespaceThatCouldNeverServe(t *testing.T) {
	options := publicOptions(nil)
	options.Bans, options.Now = noBans, func() time.Time { return start }
	if life, err := bloblife.New(options); !errors.Is(err, bloblife.ErrOptions) || life != nil {
		t.Fatalf("New: %v; want %v", err, bloblife.ErrOptions)
	}
}

// TestAPendingBlobIsDueWhereANamespaceGainsAClassifier: a blob a namespace took with no classifier is pending with
// no check set; once the namespace has a classifier, it's due at once, and served to no one until it's clean.
func TestAPendingBlobIsDueWhereANamespaceGainsAClassifier(t *testing.T) {
	before, _ := lifecycle(t, sealedOptions())
	record := upload(t, before, bob, photo, bloblife.Record{})
	after, _ := lifecycle(t, publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyClean})))
	if after.Serves(record) || !after.Due(record) {
		t.Fatalf("a blob taken with no classifier, where there is one: served %t, due %t; want not served, due",
			after.Serves(record), after.Due(record))
	}
	if clean, _ := check(t, after, record); !after.Serves(clean) {
		t.Fatalf("after its check: %v, not served; want it clean and served", clean.Safety)
	}
}

// TestAModeratorsQuarantineHoldsABlobForADecision: a quarantine that the relay's moderation orders serves the blob
// to no one, keeps it past every clock, purges its copies and drafts nothing, and leaves it flagged, so a moderator
// decides it clean, which serves it again, or blocked; a pending blob is checked no more, and a blocked one stays
// blocked.
func TestAModeratorsQuarantineHoldsABlobForADecision(t *testing.T) {
	life, _ := lifecycle(t, publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyClean})))
	served, _ := check(t, life, upload(t, life, bob, photo, bloblife.Record{}))
	quarantined, effects := life.Quarantine(served)
	if quarantined.Safety != contract.SafetyFlagged || !quarantined.Quarantined || life.Serves(quarantined) ||
		!effects.Purge || effects.Draft != nil || effects.Removal != "" || life.Retain(quarantined).Removal != "" {
		t.Fatalf("a served blob quarantined: %+v, %+v; want it flagged, held, not served, purged, no draft",
			quarantined, effects)
	}
	if served.Quarantined || served.Safety != contract.SafetyClean {
		t.Fatalf("Quarantine changed the record it was given: %+v", served)
	}
	if clean, err := life.Decide(quarantined, contract.SafetyClean); err != nil || !life.Serves(clean) {
		t.Fatalf("a quarantined blob found clean: %+v, %v; want it served again", clean, err)
	}
	if blocked, err := life.Decide(quarantined, contract.SafetyBlocked); err != nil ||
		blocked.Safety != contract.SafetyBlocked || life.Serves(blocked) {
		t.Fatalf("a quarantined blob blocked: %+v, %v; want it blocked, not served", blocked, err)
	}

	down := &contracttest.Classifier{Answer: func(contract.BlobRef) (contract.SafetyVerdict, error) {
		return contract.SafetyVerdict{}, errors.New("the service is down")
	}}
	life, clock := lifecycle(t, publicOptions(down))
	pending, _, _ := life.Check(context.Background(), upload(t, life, bob, photo, bloblife.Record{}))
	clock.Advance(time.Hour)
	if quarantined, _ := life.Quarantine(pending); life.Due(quarantined) || quarantined.Safety != contract.SafetyFlagged {
		t.Fatalf("a pending blob quarantined: %+v; want it flagged, and due for no check", quarantined)
	}

	life, _ = lifecycle(t, publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyBlocked, Label: "nudity"})))
	blocked, _ := check(t, life, upload(t, life, bob, photo, bloblife.Record{}))
	if again, effects := life.Quarantine(blocked); !reflect.DeepEqual(again, blocked) || !effects.Purge {
		t.Fatalf("a blocked blob quarantined: %+v, %+v; want it as it was, purged", again, effects)
	}
}
