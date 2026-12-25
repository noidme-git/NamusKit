package main

import (
	"context"
	"errors"

	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/rights"
)

// vanishKind is the kind of a request to vanish (NIP-62).
const vanishKind nostr.Kind = 62

// vanishRequests is the filter of the requests to vanish the relay takes: kind 62, whoever signed them, as the
// worker's rights check that each names this relay, or every relay, and that its key signed it.
func vanishRequests() nostr.Filter {
	return nostr.Filter{Kinds: []nostr.Kind{vanishKind}}
}

// takeVanish carries out request, a request to vanish the relay took, with the worker's rights, as the follower of
// such requests hands it on, and counts how it ends: carried out, as one taken again, which finds its case decided
// and does nothing more; refused, as one for another relay, or one its key didn't sign, for which nothing is opened,
// and which taking it again refuses again; or stuck, as one whose plan needs a service the worker can't reach yet, or
// a record it can't read yet, which leaves the request's case open, in the queue, for staff to carry out once the
// worker can. One whose case's plan runs already, as one a stop cut short that the executor resumes, it leaves to that
// run. It returns an error only for a failure trying again may mend, such as a store that failed, which stops the
// follower, so it reads the request again after a wait.
func (o *opened) takeVanish(ctx context.Context, request nostr.Event) error {
	_, err := o.rights.Vanish(ctx, request)
	switch {
	case err == nil:
		o.worker.tally.Add("vanishes.carried", 1)
	case errors.Is(err, executor.ErrBusy):
	case isRefusedRequest(err):
		o.worker.tally.Add("vanishes.refused", 1)
	case isStuckRequest(err):
		o.worker.tally.Add("vanishes.stuck", 1)
	default:
		return err
	}
	return nil
}

// isRefusedRequest reports whether err is the refusal of a request to vanish its plan refuses for good, whatever the
// worker reaches: one that isn't one, isn't dated as one, isn't signed by its key, or isn't for this relay.
func isRefusedRequest(err error) bool {
	for _, refusal := range []error{plans.ErrNotVanish, plans.ErrDate, plans.ErrUnsigned, plans.ErrNotThisRelay} {
		if errors.Is(err, refusal) {
			return true
		}
	}
	return false
}

// isStuckRequest reports whether err stops a request to vanish in a way taking it again can't mend while the worker
// stays as it is: a step whose target it wasn't given, one that failed for good, the executor's options, a ticket
// number another case holds, a period package rights refuses, a record the worker has no way to read yet, and the
// instance's own refusals (another plans.Error).
func isStuckRequest(err error) bool {
	if _, isPlans := errors.AsType[plans.Error](err); isPlans {
		return true
	}
	for _, stuck := range []error{executor.ErrNoTarget, executor.ErrFinal, executor.ErrOptions, rights.ErrTaken,
		rights.ErrPeriod, errNotRead} {
		if errors.Is(err, stuck) {
			return true
		}
	}
	return false
}
