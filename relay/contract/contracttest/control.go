package contracttest

import (
	"context"
	"slices"
	"sync"

	"github.com/noidme-git/NamusKit/relay/contract"
)

// Evicter is a fake contract.Evicter. It records each eviction it's given, as "evicter", and answers as Answer
// says.
type Evicter struct {
	// Calls, when it's set, records each call beside the test's other fakes'.
	Calls *Calls
	// Answer gives Evict's answer for an eviction Validate passes; nil evicts every one.
	Answer func(e contract.Eviction) error

	lock    sync.Mutex
	evicted []contract.Eviction
}

// Evict records a copy of e, then returns ctx's error when ctx has ended, e's refusals when Validate refuses it, or
// else Answer's.
func (f *Evicter) Evict(ctx context.Context, e contract.Eviction) error {
	f.Calls.record("evicter", "Evict")
	f.lock.Lock()
	f.evicted = append(f.evicted, copyEviction(e))
	f.lock.Unlock()
	if err := ctx.Err(); err != nil {
		return err
	}
	if err := e.Validate(); err != nil {
		return err
	}
	if f.Answer == nil {
		return nil
	}
	return f.Answer(e)
}

// Evicted returns copies of the evictions Evict was given, in order.
func (f *Evicter) Evicted() []contract.Eviction {
	f.lock.Lock()
	defer f.lock.Unlock()
	evicted := make([]contract.Eviction, len(f.evicted))
	for index, e := range f.evicted {
		evicted[index] = copyEviction(e)
	}
	return evicted
}

// copyEviction copies e's lists, so neither its giver nor a test that changes what Evicted returns changes the record.
func copyEviction(e contract.Eviction) contract.Eviction {
	return contract.Eviction{IDs: slices.Clone(e.IDs), Addresses: slices.Clone(e.Addresses), Keys: slices.Clone(e.Keys),
		Hashes: slices.Clone(e.Hashes)}
}

// BlobRemover is a fake contract.BlobRemover. It records each hash it's asked to delete or to quarantine, as
// "blob-remover", and answers as DeleteAnswer and QuarantineAnswer say.
type BlobRemover struct {
	// Calls, when it's set, records each call beside the test's other fakes'.
	Calls *Calls
	// DeleteAnswer gives DeleteBlob's answer for a hash that is one; nil deletes every blob.
	DeleteAnswer func(hash string) error
	// QuarantineAnswer gives Quarantine's answer for a hash that is one; nil quarantines every blob.
	QuarantineAnswer func(hash string) error

	lock        sync.Mutex
	deleted     []string
	quarantined []string
}

// DeleteBlob records hash, then returns ctx's error when ctx has ended, nostr.NotLowercaseHex for a hash that isn't
// 64 lowercase hex digits, or else DeleteAnswer's.
func (f *BlobRemover) DeleteBlob(ctx context.Context, hash string) error {
	f.Calls.record("blob-remover", "DeleteBlob")
	f.lock.Lock()
	f.deleted = append(f.deleted, hash)
	f.lock.Unlock()
	return answerForBlob(ctx, hash, f.DeleteAnswer)
}

// Quarantine records hash, then returns ctx's error when ctx has ended, nostr.NotLowercaseHex for a hash that isn't
// 64 lowercase hex digits, or else QuarantineAnswer's.
func (f *BlobRemover) Quarantine(ctx context.Context, hash string) error {
	f.Calls.record("blob-remover", "Quarantine")
	f.lock.Lock()
	f.quarantined = append(f.quarantined, hash)
	f.lock.Unlock()
	return answerForBlob(ctx, hash, f.QuarantineAnswer)
}

// answerForBlob gives a BlobRemover's answer for hash: ctx's error, the hash's refusal, or answer's, when answer
// isn't nil.
func answerForBlob(ctx context.Context, hash string, answer func(hash string) error) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	if err := (contract.Ref{Type: contract.RefBlob, Value: hash}).Validate(); err != nil {
		return err
	}
	if answer == nil {
		return nil
	}
	return answer(hash)
}

// Deleted returns the hashes DeleteBlob was asked to delete, in order.
func (f *BlobRemover) Deleted() []string {
	f.lock.Lock()
	defer f.lock.Unlock()
	return slices.Clone(f.deleted)
}

// Quarantined returns the hashes Quarantine was asked to quarantine, in order.
func (f *BlobRemover) Quarantined() []string {
	f.lock.Lock()
	defer f.lock.Unlock()
	return slices.Clone(f.quarantined)
}

// Reconciler is a fake contract.Reconciler. It counts its runs, records each as "reconciler", and answers as Answer
// says.
type Reconciler struct {
	// Calls, when it's set, records each call beside the test's other fakes'.
	Calls *Calls
	// Answer gives Reconcile's answer for its run, counted from 1; nil succeeds every time.
	Answer func(run int) error

	lock sync.Mutex
	runs int
}

// Reconcile counts and records the run, then returns ctx's error when ctx has ended, or else Answer's.
func (f *Reconciler) Reconcile(ctx context.Context) error {
	f.Calls.record("reconciler", "Reconcile")
	f.lock.Lock()
	f.runs++
	run := f.runs
	f.lock.Unlock()
	if err := ctx.Err(); err != nil {
		return err
	}
	if f.Answer == nil {
		return nil
	}
	return f.Answer(run)
}

// Runs returns how many times Reconcile was called.
func (f *Reconciler) Runs() int {
	f.lock.Lock()
	defer f.lock.Unlock()
	return f.runs
}

// HealthReporter is a fake contract.HealthReporter. It counts the times it's asked, records each as "health", and
// answers as Answer says.
type HealthReporter struct {
	// Calls, when it's set, records each call beside the test's other fakes'.
	Calls *Calls
	// Answer gives Health's answer; nil reports a service that is ready, with nothing more to say.
	Answer func() (contract.Health, error)

	lock  sync.Mutex
	asked int
}

// Health counts and records the call, then returns ctx's error when ctx has ended, or else Answer's.
func (f *HealthReporter) Health(ctx context.Context) (contract.Health, error) {
	f.Calls.record("health", "Health")
	f.lock.Lock()
	f.asked++
	f.lock.Unlock()
	if err := ctx.Err(); err != nil {
		return contract.Health{}, err
	}
	if f.Answer == nil {
		return contract.Health{Ready: true}, nil
	}
	return f.Answer()
}

// Asked returns how many times Health was called.
func (f *HealthReporter) Asked() int {
	f.lock.Lock()
	defer f.lock.Unlock()
	return f.asked
}
