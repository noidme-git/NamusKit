package bloblife

import (
	"context"
	"fmt"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/contract"
)

// Effects are what the server carries out after a decision, beyond keeping the record it returns.
type Effects struct{}

// Due reports whether the classifier is to be asked about record now: the namespace has one, the blob is pending,
// and its next check has come. The server asks, with Check, when a blob is uploaded and whenever its clock passes a
// pending blob's NextCheck.
func (l *Lifecycle) Due(record Record) bool {
	return l.classifier != nil && record.Safety == contract.SafetyPending && !record.NextCheck.IsZero() &&
		!l.now().Before(record.NextCheck)
}

// Check asks the classifier about record when its check is due, and returns the record its verdict makes: clean,
// which the server serves; or flagged or blocked, which are quarantined, served to no one and kept for a moderator,
// with the classifier's label. A check that isn't due asks nothing and returns record as it is.
func (l *Lifecycle) Check(ctx context.Context, record Record) (Record, Effects, error) {
	if !l.Due(record) {
		return record, Effects{}, nil
	}
	verdict, err := l.classifier.Check(ctx, record.Blob)
	if err != nil {
		return record, Effects{}, err
	}
	switch verdict.State {
	case contract.SafetyClean:
		record.Safety, record.NextCheck = contract.SafetyClean, time.Time{}
	case contract.SafetyFlagged, contract.SafetyBlocked:
		record.Safety, record.Label, record.Quarantined, record.NextCheck = verdict.State, verdict.Label, true,
			time.Time{}
	}
	return record, Effects{}, nil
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
