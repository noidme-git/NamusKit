package bloblife

import (
	"context"
	"fmt"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/contract"
)

// Due reports whether the classifier is to be asked about record now: the namespace has one, the record is of a blob,
// which is pending, and its next check has come, as it has at once for a new blob, and for one taken before the
// namespace had a classifier. The server asks, with Check, when a blob is uploaded and whenever its clock passes a
// pending blob's NextCheck, and only of a blob it isn't asking about already: Due reads the record alone, so it stays
// true while a check is in flight.
func (l *Lifecycle) Due(record Record) bool {
	return l.classifier != nil && !record.none() && record.Safety == contract.SafetyPending &&
		!l.now().Before(record.NextCheck)
}

// SafetySource is the source of the drafts a safety check writes, as a ticket names the part of the relay that wrote
// it.
const SafetySource = "blob.safety"

// The reasons a safety check's drafts give beside its classifier's labels.
const (
	// BlockedReasonID is the reason of every draft a block writes, whatever the classifier's label, which gives the
	// draft its clock class: the moderation worker, the ban list's one writer, bans the blob's hash on a draft from
	// SafetySource for this reason, so the relay refuses the blob everywhere, as contract.SafetyBlocked says. No
	// flag's draft gives it.
	BlockedReasonID = "blob.blocked"
	// FlaggedReasonID is the reason of a flag's draft, and its record's label, when the classifier's label is no
	// reason id, or is BlockedReasonID, which only a block gives.
	FlaggedReasonID = "blob.flagged"
)

// Finding is what one safety check found about a blob, as Check returns it: the classifier's verdict, or the fault
// that kept it from one, and the try it was asked in. Apply applies it to the blob's record. Its zero value is no
// finding, which applies to no record.
type Finding struct {
	blob    contract.BlobRef
	round   int
	verdict contract.SafetyVerdict
	err     error
}

// Err is why the check reached no verdict, for the server to log, in counts: the classifier's error as it returned
// it, or ErrVerdict for a verdict with no state; nil when the classifier answered, undecided too. Either way the
// finding is applied, as any other: a check that reaches no verdict is no failure of the server's, and Apply sets the
// blob's next try.
func (f Finding) Err() error {
	return f.err
}

// Check asks the classifier about the blob of record, a record that is Due, and returns what it found, for Apply. It
// changes no record, so the server holds nothing while the classifier, often a service outside it, takes its time;
// once Check returns, the server holds the blob, reads its record again and applies the finding to that. A namespace
// with no classifier asks nothing and returns no finding, as for a record of no blob. The server asks one check at a
// time about a blob: a second asked while the first is in flight costs the classifier another call, and its finding
// moves the blob no further than the first's does (Apply).
func (l *Lifecycle) Check(ctx context.Context, record Record) Finding {
	if l.classifier == nil || record.none() {
		return Finding{}
	}
	blob := record.Blob
	verdict, err := l.classifier.Check(ctx, blob)
	switch {
	case err != nil:
		verdict = contract.SafetyVerdict{}
	case verdict.State != contract.SafetyPending && verdict.State != contract.SafetyClean &&
		verdict.State != contract.SafetyFlagged && verdict.State != contract.SafetyBlocked:
		verdict, err = contract.SafetyVerdict{}, ErrVerdict
	}
	return Finding{blob: blob, round: record.Tries, verdict: verdict, err: err}
}

// Apply applies finding, from Check, to record, the blob's record as the server holds it once Check has returned,
// and returns the record its verdict makes:
//
//   - clean, which the server serves;
//   - flagged or blocked, which are quarantined, served to no one and kept for a moderator, labelled with the
//     classifier's label, or FlaggedReasonID or BlockedReasonID, by the state, when that is no reason id. Its
//     Effects hold a ticket draft about the blob from SafetySource, of the clock class the policy gives the label,
//     naming the owners' keys, and purge the blob's copies, which a namespace that serves pending blobs may have
//     served. A flag's draft gives the label as its reason, so a moderator Decides the blob; a block's gives
//     BlockedReasonID, on which the moderation worker bans the blob's hash, so the relay refuses it everywhere, and
//     the server refuses its uploads meanwhile (Upload);
//   - pending still, when the check reached no verdict: the classifier returned an error or an answer with no state,
//     which finding's Err gives, or an undecided verdict. The blob is due again after a wait that doubles with each
//     try in a row, from the policy's RetryFirst up to its RetryLongest; the server checks it again once its clock
//     passes the record's NextCheck. Such a finding counts its try only in the try it was asked in: once another
//     check's finding has counted that try, it applies nothing, so two checks asked of a blob at once wait once.
//
// A finding applies only to the pending blob it is about. Another decision stored while the classifier took its time
// stands: to a record that is no longer pending, as after a moderator's quarantine, to the zero Record of a blob a
// takedown or its last owner's delete removed meanwhile, or to a record of another blob, Apply applies nothing, and
// record comes back as it is, with no effects.
func (l *Lifecycle) Apply(record Record, finding Finding) (Record, Effects) {
	if finding.blob.Hash == "" || record.Blob.Hash != finding.blob.Hash || record.Safety != contract.SafetyPending {
		return record, Effects{}
	}
	now := l.now()
	switch verdict := finding.verdict; verdict.State {
	case contract.SafetyClean:
		record.Safety, record.NextCheck, record.Tries = contract.SafetyClean, time.Time{}, 0
		return record, Effects{}
	case contract.SafetyFlagged, contract.SafetyBlocked:
		record.Safety, record.NextCheck, record.Tries = verdict.State, time.Time{}, 0
		record.Label, record.Quarantined = labelOf(verdict), true
		reason := record.Label
		if verdict.State == contract.SafetyBlocked {
			reason = BlockedReasonID
		}
		ticket := draft(record, reason, l.classOf(record.Label), SafetySource, now, nil)
		return record, Effects{Draft: &ticket, Purge: true}
	}
	if record.Tries != finding.round {
		return record, Effects{}
	}
	return l.retry(record, now), Effects{}
}

// retry is record pending, with one try more, due again at now and the wait for its tries.
func (l *Lifecycle) retry(record Record, now time.Time) Record {
	record.Tries++
	wait := l.policy.RetryFirst
	for range record.Tries - 1 {
		if wait > l.policy.RetryLongest/2 {
			wait = l.policy.RetryLongest
			break
		}
		wait *= 2
	}
	record.Safety, record.NextCheck = contract.SafetyPending, now.Add(min(wait, l.policy.RetryLongest))
	return record
}

// labelOf is the label the record of a blob of verdict's, flagged or blocked, keeps: the classifier's, when that is a
// reason id and not, for a flag, a block's reason; or else its state's own.
func labelOf(verdict contract.SafetyVerdict) string {
	blocked := verdict.State == contract.SafetyBlocked
	switch {
	case bans.IsReasonID(verdict.Label) && (blocked || verdict.Label != BlockedReasonID):
		return verdict.Label
	case blocked:
		return BlockedReasonID
	}
	return FlaggedReasonID
}

// Serves reports whether the server serves record's blob now: it has an owner and isn't quarantined, the ban list
// doesn't ban its hash, and it's clean, or pending in a namespace that serves pending blobs. A flagged or blocked
// blob is served to no one, and nor is one its last owner deleted, which a ticket holds.
func (l *Lifecycle) Serves(record Record) bool {
	if record.Quarantined || len(record.Owners) == 0 {
		return false
	}
	if _, banned := l.bans().Match(bans.Hash, record.Blob.Hash, l.now()); banned {
		return false
	}
	switch record.Safety {
	case contract.SafetyClean:
		return true
	case contract.SafetyPending:
		return l.policy.ServePending
	}
	return false
}

// Decide records a moderator's decision on a flagged blob, and returns its new record: clean, which lifts its
// quarantine, drops its label and serves it again; or blocked, which keeps it from everyone until a takedown deletes
// it. Any other decision, or one on a blob that isn't flagged, is refused with an error that wraps ErrDecision, and
// record comes back as it was.
func (l *Lifecycle) Decide(record Record, to contract.SafetyState) (Record, error) {
	if record.Safety != contract.SafetyFlagged {
		return record, fmt.Errorf("%w: only a flagged blob is decided", ErrDecision)
	}
	switch to {
	case contract.SafetyClean:
		record.Safety, record.Label, record.Quarantined = contract.SafetyClean, "", false
	case contract.SafetyBlocked:
		record.Safety = contract.SafetyBlocked
	default:
		return record, fmt.Errorf("%w: a flagged blob is found clean or blocked", ErrDecision)
	}
	return record, nil
}

// Quarantine decides on a moderator's quarantine of the blob, as the relay's moderation orders one through the
// server's control socket (contract.BlobRemover): it returns record quarantined, served to no one and kept past every
// retention clock, and flagged, so no classifier is asked about it again and a moderator Decides it clean or blocked;
// a blocked blob stays blocked. Its Effects purge the blob's copies and draft nothing, since the order comes from a
// case already open. A quarantine of no blob, as one run again after the blob went, comes back with it as it is and
// no effects.
func (l *Lifecycle) Quarantine(record Record) (Record, Effects) {
	if record.none() {
		return record, Effects{}
	}
	if record.Safety != contract.SafetyBlocked {
		record.Safety = contract.SafetyFlagged
	}
	record.Quarantined, record.NextCheck, record.Tries = true, time.Time{}, 0
	return record, Effects{Purge: true}
}
