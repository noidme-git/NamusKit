package bloblife_test

import (
	"context"
	"errors"
	"fmt"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/contract/contracttest"
)

// classes are a namespace's clock classes by the labels its classifier gives.
func classes() map[string]string {
	return map[string]string{"nudity": "intimate-images", "abuse.match": "child-safety"}
}

// TestAFlagOrABlockDraftsATicket: a flagged or blocked blob gets a ticket draft about it, from "blob.safety", of the
// clock class the policy gives the classifier's label or its default, with the time and the owners' keys; a clean
// blob gets none. A flag's reason is its label, and a block's is "blob.blocked", whatever its label. The record keeps
// the label, or, for a label that is no reason ID, or none, the state's own; a flag never takes a block's reason.
func TestAFlagOrABlockDraftsATicket(t *testing.T) {
	tests := []struct {
		name                 string
		verdict              contract.SafetyVerdict
		label, reason, class string
	}{
		{"a flag with a label the policy names", contract.SafetyVerdict{State: contract.SafetyFlagged, Label: "nudity"},
			"nudity", "nudity", "intimate-images"},
		{"a block with a label the policy names",
			contract.SafetyVerdict{State: contract.SafetyBlocked, Label: "abuse.match"}, "abuse.match", "blob.blocked",
			"child-safety"},
		{"a flag with a label the policy doesn't name",
			contract.SafetyVerdict{State: contract.SafetyFlagged, Label: "violence"}, "violence", "violence", "review"},
		{"a block with a label the policy doesn't name",
			contract.SafetyVerdict{State: contract.SafetyBlocked, Label: "violence"}, "violence", "blob.blocked",
			"review"},
		{"a flag with no label", contract.SafetyVerdict{State: contract.SafetyFlagged}, "blob.flagged", "blob.flagged",
			"review"},
		{"a block with no label", contract.SafetyVerdict{State: contract.SafetyBlocked}, "blob.blocked", "blob.blocked",
			"review"},
		{"a label in capitals", contract.SafetyVerdict{State: contract.SafetyFlagged, Label: "Nudity"},
			"blob.flagged", "blob.flagged", "review"},
		{"a label longer than a reason ID", contract.SafetyVerdict{State: contract.SafetyBlocked,
			Label: strings.Repeat("a", 65)}, "blob.blocked", "blob.blocked", "review"},
		{"a flag labelled as a block's reason",
			contract.SafetyVerdict{State: contract.SafetyFlagged, Label: "blob.blocked"}, "blob.flagged",
			"blob.flagged", "review"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			options := publicOptions(answers(tc.verdict))
			options.Policy.Classes = classes()
			life, clock := lifecycle(t, options)
			record := upload(t, life, bob, photo, upload(t, life, alice, photo, bloblife.Record{}))
			clock.Advance(time.Minute)
			checked, effects := check(life, record)
			want := contract.TicketDraft{Subject: contract.Ref{Type: contract.RefBlob, Value: photo.Hash},
				ReasonID: tc.reason, Class: tc.class, Source: "blob.safety", At: start.Add(time.Minute),
				Refs: keyRefs(sortedKeys(alice, bob)...)}
			if effects.Draft == nil || !reflect.DeepEqual(*effects.Draft, want) {
				t.Fatalf("draft %+v; want %+v", effects.Draft, want)
			}
			if err := effects.Draft.Validate(); err != nil {
				t.Fatalf("the draft doesn't validate: %v", err)
			}
			if checked.Label != tc.label {
				t.Fatalf("label %q; want %q", checked.Label, tc.label)
			}
		})
	}

	life, _ := lifecycle(t, publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyClean})))
	if _, effects := check(life, upload(t, life, bob, photo, bloblife.Record{})); effects.Draft != nil {
		t.Fatalf("a clean blob drafted %+v", effects.Draft)
	}
}

// TestABlocksDraftDiffersFromAFlagsWithItsLabel: of a flag and a block with one label, the moderation worker, the
// ban list's one writer, reads which bans the blob's hash: only the block's draft gives BlockedReasonID as its
// reason, from SafetySource, and both give the clock class of their label.
func TestABlocksDraftDiffersFromAFlagsWithItsLabel(t *testing.T) {
	drafted := func(t *testing.T, verdict contract.SafetyVerdict) contract.TicketDraft {
		t.Helper()
		options := publicOptions(answers(verdict))
		options.Policy.Classes = classes()
		life, _ := lifecycle(t, options)
		_, effects := check(life, upload(t, life, bob, photo, bloblife.Record{}))
		if effects.Draft == nil {
			t.Fatalf("a %v verdict drafted nothing", verdict.State)
		}
		return *effects.Draft
	}
	for _, label := range []string{"abuse.match", "nudity", "violence", "", "blob.blocked"} {
		t.Run(label, func(t *testing.T) {
			flag := drafted(t, contract.SafetyVerdict{State: contract.SafetyFlagged, Label: label})
			block := drafted(t, contract.SafetyVerdict{State: contract.SafetyBlocked, Label: label})
			if block.ReasonID != bloblife.BlockedReasonID || block.Source != bloblife.SafetySource {
				t.Fatalf("a block's draft: reason %q from %q; want %q from %q", block.ReasonID, block.Source,
					bloblife.BlockedReasonID, bloblife.SafetySource)
			}
			if flag.ReasonID == block.ReasonID {
				t.Fatalf("a flag's draft gives a block's reason, %q", flag.ReasonID)
			}
			if label == "abuse.match" && (flag.Class != "child-safety" || block.Class != "child-safety") {
				t.Fatalf("classes %q and %q; want both %q, the label's", flag.Class, block.Class, "child-safety")
			}
		})
	}
}

// TestAClassifierErrorKeepsTheBlobPendingAndRetriesOnTheClock: a check that reaches no verdict, by an error or an
// undecided answer, is no failure: its finding gives the classifier's error for the server to log, and applied, it
// leaves the blob pending, served to no one, with no effects, and due again after a wait that doubles with each try
// up to the policy's longest; the next verdict ends the waits.
func TestAClassifierErrorKeepsTheBlobPendingAndRetriesOnTheClock(t *testing.T) {
	down := errors.New("the service is down")
	tries := 0
	script := []func() (contract.SafetyVerdict, error){
		func() (contract.SafetyVerdict, error) { return contract.SafetyVerdict{}, down },
		func() (contract.SafetyVerdict, error) {
			return contract.SafetyVerdict{State: contract.SafetyPending}, nil
		},
		func() (contract.SafetyVerdict, error) { return contract.SafetyVerdict{}, down },
		func() (contract.SafetyVerdict, error) { return contract.SafetyVerdict{}, down },
		func() (contract.SafetyVerdict, error) {
			return contract.SafetyVerdict{State: contract.SafetyClean}, nil
		},
	}
	classifier := &contracttest.Classifier{Answer: func(contract.BlobRef) (contract.SafetyVerdict, error) {
		tries++
		return script[tries-1]()
	}}
	options := publicOptions(classifier)
	options.Policy.RetryFirst, options.Policy.RetryLongest = 10*time.Second, 30*time.Second
	life, clock := lifecycle(t, options)
	record := upload(t, life, bob, photo, bloblife.Record{})

	for index, wait := range []time.Duration{10 * time.Second, 20 * time.Second, 30 * time.Second, 30 * time.Second} {
		finding := life.Check(context.Background(), record)
		if err := finding.Err(); (index != 1) != errors.Is(err, down) || index == 1 && err != nil {
			t.Fatalf("try %d: %v; want the classifier's error, or none for its undecided answer", index+1, err)
		}
		var effects bloblife.Effects
		record, effects = life.Apply(record, finding)
		if record.Safety != contract.SafetyPending || life.Serves(record) || life.Due(record) ||
			effects != (bloblife.Effects{}) {
			t.Fatalf("try %d: %v, served %t, due %t, %+v; want pending, not served, not due, no effects", index+1,
				record.Safety, life.Serves(record), life.Due(record), effects)
		}
		clock.Advance(wait - time.Second)
		if life.Due(record) {
			t.Fatalf("try %d: due before the wait of %v", index+1, wait)
		}
		clock.Advance(time.Second)
		if !life.Due(record) {
			t.Fatalf("try %d: not due after a wait of %v", index+1, wait)
		}
	}
	clean, _ := check(life, record)
	if clean.Safety != contract.SafetyClean || !life.Serves(clean) || !clean.NextCheck.IsZero() || clean.Tries != 0 {
		t.Fatalf("after the verdict: %+v; want clean, served, with no check or try left", clean)
	}
}

// TestTwoChecksInFlightCountOneTry: a second check of a blob asked while the first is in flight, as a sweeper may ask
// of a blob its upload is having checked, counts no second try when both reach no verdict, so the wait grows once; a
// verdict from the second still applies, since it's about the same bytes.
func TestTwoChecksInFlightCountOneTry(t *testing.T) {
	down := errors.New("the service is down")
	tests := []struct {
		name   string
		second func() (contract.SafetyVerdict, error)
		want   contract.SafetyState
		tries  int
	}{
		{"two errors", func() (contract.SafetyVerdict, error) { return contract.SafetyVerdict{}, down },
			contract.SafetyPending, 1},
		{"an error, then an undecided answer", func() (contract.SafetyVerdict, error) {
			return contract.SafetyVerdict{State: contract.SafetyPending}, nil
		}, contract.SafetyPending, 1},
		{"an error, then a clean verdict", func() (contract.SafetyVerdict, error) {
			return contract.SafetyVerdict{State: contract.SafetyClean}, nil
		}, contract.SafetyClean, 0},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			script := []func() (contract.SafetyVerdict, error){
				func() (contract.SafetyVerdict, error) { return contract.SafetyVerdict{}, down },
				tc.second,
			}
			calls := 0
			classifier := &contracttest.Classifier{Answer: func(contract.BlobRef) (contract.SafetyVerdict, error) {
				calls++
				return script[calls-1]()
			}}
			life, clock := lifecycle(t, publicOptions(classifier))
			read := upload(t, life, bob, photo, bloblife.Record{})
			first, second := life.Check(context.Background(), read), life.Check(context.Background(), read)
			record, _ := life.Apply(read, first)
			record, _ = life.Apply(record, second)
			if record.Safety != tc.want || record.Tries != tc.tries {
				t.Fatalf("after both findings: %v, %d tries; want %v, %d", record.Safety, record.Tries, tc.want,
					tc.tries)
			}
			if want := clock.Now().Add(bloblife.DefaultRetryFirst); tc.tries == 1 && !record.NextCheck.Equal(want) {
				t.Fatalf("next check %v; want %v, the first wait", record.NextCheck, want)
			}
		})
	}
}

// TestAVerdictOfNoStateIsNoVerdict: a classifier's answer with a state that isn't one is a finding whose error is
// ErrVerdict, and the blob stays pending and waits for its next try, as for an error.
func TestAVerdictOfNoStateIsNoVerdict(t *testing.T) {
	life, clock := lifecycle(t, publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyState(9)})))
	pending := upload(t, life, bob, photo, bloblife.Record{})
	finding := life.Check(context.Background(), pending)
	record, effects := life.Apply(pending, finding)
	if !errors.Is(finding.Err(), bloblife.ErrVerdict) || record.Safety != contract.SafetyPending ||
		effects != (bloblife.Effects{}) {
		t.Fatalf("Check: %v, %v, %+v; want %v, pending, no effects", finding.Err(), record.Safety, effects,
			bloblife.ErrVerdict)
	}
	if want := clock.Now().Add(bloblife.DefaultRetryFirst); !record.NextCheck.Equal(want) {
		t.Fatalf("next check %v; want %v, the default first wait", record.NextCheck, want)
	}
}

// TestNewRefusesSafetyRulesThatBreakTheirRules: a namespace with a classifier needs a default class; every class and
// label is a name; and the waits are zero or more, the first no longer than the longest.
func TestNewRefusesSafetyRulesThatBreakTheirRules(t *testing.T) {
	tests := []struct {
		name   string
		change func(*bloblife.Policy)
	}{
		{"no default class", func(p *bloblife.Policy) { p.DefaultClass = "" }},
		{"a default class that isn't a name", func(p *bloblife.Policy) { p.DefaultClass = "Review" }},
		{"a class that isn't a name", func(p *bloblife.Policy) { p.Classes = map[string]string{"nudity": "a b"} }},
		{"a label that isn't a name", func(p *bloblife.Policy) { p.Classes = map[string]string{"A": "review"} }},
		{"a first wait below zero", func(p *bloblife.Policy) { p.RetryFirst = -time.Second }},
		{"a longest wait below zero", func(p *bloblife.Policy) { p.RetryLongest = -time.Second }},
		{"a first wait longer than the longest", func(p *bloblife.Policy) {
			p.RetryFirst, p.RetryLongest = time.Hour, time.Minute
		}},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			options := publicOptions(answers(contract.SafetyVerdict{State: contract.SafetyClean}))
			options.Policy.Classes = classes()
			options.Bans, options.Now = noBans, func() time.Time { return start }
			tc.change(&options.Policy)
			if life, err := bloblife.New(options); !errors.Is(err, bloblife.ErrOptions) || life != nil {
				t.Fatalf("New: %v; want %v", err, bloblife.ErrOptions)
			}
		})
	}
}

// TestADraftNamesEveryOwner: the most owners a policy may keep fit in one draft, so a ticket about a blob names every
// key that uploaded it; a policy that keeps more is refused.
func TestADraftNamesEveryOwner(t *testing.T) {
	longest := contract.SafetyVerdict{State: contract.SafetyBlocked, Label: strings.Repeat("a", 64)}
	options := publicOptions(answers(longest))
	options.Policy.MaxOwners = bloblife.MostOwners
	options.Policy.DefaultClass = strings.Repeat("b", 64)
	life, _ := lifecycle(t, options)
	record := bloblife.Record{}
	for index := range bloblife.MostOwners {
		record = upload(t, life, fmt.Sprintf("%064x", index+1), photo, record)
	}
	_, effects := check(life, record)
	if effects.Draft == nil || len(effects.Draft.Refs) != bloblife.MostOwners {
		t.Fatalf("draft %+v; want one naming all %d owners", effects.Draft, bloblife.MostOwners)
	}
	if err := effects.Draft.Validate(); err != nil {
		t.Fatalf("a draft naming %d owners doesn't validate: %v", bloblife.MostOwners, err)
	}

	options.Policy.MaxOwners = bloblife.MostOwners + 1
	options.Bans, options.Now = noBans, func() time.Time { return start }
	if life, err := bloblife.New(options); !errors.Is(err, bloblife.ErrOptions) || life != nil {
		t.Fatalf("New with %d owners: %v; want %v", bloblife.MostOwners+1, err, bloblife.ErrOptions)
	}
}

// keyRefs names keys as a ticket's references.
func keyRefs(keys ...string) []contract.Ref {
	refs := make([]contract.Ref, len(keys))
	for index, key := range keys {
		refs[index] = contract.Ref{Type: contract.RefKey, Value: key}
	}
	return refs
}
