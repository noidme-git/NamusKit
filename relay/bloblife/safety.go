package bloblife

import (
	"context"
	"fmt"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/contract"
)

// Effects are what the server carries out after a decision, beyond keeping the record it returns.
type Effects struct {
	// Draft is a ticket for the moderators; nil for none.
	Draft *contract.TicketDraft
}

// Due reports whether the classifier is to be asked about record now: the namespace has one, the blob is pending,
// and its next check has come. The server asks, with Check, when a blob is uploaded and whenever its clock passes a
// pending blob's NextCheck.
func (l *Lifecycle) Due(record Record) bool {
	return l.classifier != nil && record.Safety == contract.SafetyPending && !record.NextCheck.IsZero() &&
		!l.now().Before(record.NextCheck)
}

// DraftSource is the source of the drafts a Lifecycle writes, as a ticket names the part of the relay that wrote it.
const DraftSource = "blob.safety"

// Check asks the classifier about record when its check is due, and returns the record its verdict makes:
//
//   - clean, which the server serves;
//   - flagged or blocked, which are quarantined, served to no one and kept for a moderator, labelled with the
//     classifier's label, or "blob.flagged" or "blob.blocked" when that is no name. Its Effects hold a ticket draft
//     about the blob from DraftSource, for that reason, of the clock class the policy gives the label, naming the
//     owners' keys;
//   - pending still, when the classifier reached no verdict: it returned an error, which Check returns as it is, or
//     an undecided verdict, or one with no state, for which Check returns ErrVerdict. The blob is due again after a
//     wait that doubles with each try in a row, from the policy's RetryFirst up to its RetryLongest; the server runs
//     Check again once its clock passes the record's NextCheck.
//
// A check that isn't due asks nothing and returns record as it is.
func (l *Lifecycle) Check(ctx context.Context, record Record) (Record, Effects, error) {
	if !l.Due(record) {
		return record, Effects{}, nil
	}
	verdict, err := l.classifier.Check(ctx, record.Blob)
	now := l.now()
	if err != nil {
		return l.retry(record, now), Effects{}, err
	}
	switch verdict.State {
	case contract.SafetyPending:
		return l.retry(record, now), Effects{}, nil
	case contract.SafetyClean:
		record.Safety, record.NextCheck, record.Tries = contract.SafetyClean, time.Time{}, 0
		return record, Effects{}, nil
	case contract.SafetyFlagged, contract.SafetyBlocked:
		record.Safety, record.NextCheck, record.Tries = verdict.State, time.Time{}, 0
		record.Label, record.Quarantined = reasonOf(verdict), true
		draft := l.draft(record, now)
		return record, Effects{Draft: &draft}, nil
	}
	return l.retry(record, now), Effects{}, ErrVerdict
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

// reasonOf is the reason a ticket about a blob of verdict's gives: its label, when that is a name, or else its
// state's own.
func reasonOf(verdict contract.SafetyVerdict) string {
	switch {
	case isName(verdict.Label):
		return verdict.Label
	case verdict.State == contract.SafetyBlocked:
		return "blob.blocked"
	}
	return "blob.flagged"
}

// draft is the ticket draft about record, written at now.
func (l *Lifecycle) draft(record Record, now time.Time) contract.TicketDraft {
	class, named := l.policy.Classes[record.Label]
	if !named {
		class = l.policy.DefaultClass
	}
	var refs []contract.Ref
	for _, owner := range record.Owners {
		refs = append(refs, contract.Ref{Type: contract.RefKey, Value: owner})
	}
	return contract.TicketDraft{Subject: contract.Ref{Type: contract.RefBlob, Value: record.Blob.Hash},
		ReasonID: record.Label, Class: class, Source: DraftSource, At: now, Refs: refs}
}

// Serves reports whether the server serves record's blob now: it isn't quarantined, the ban list doesn't ban its
// hash, and it's clean, or pending in a namespace that serves pending blobs. A flagged or blocked blob is served to
// no one.
func (l *Lifecycle) Serves(record Record) bool {
	if record.Quarantined {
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
