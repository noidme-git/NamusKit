package facts

import (
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Error is a refusal of the store's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrNotHeld is an ID the store holds no event by for a moderator to decide on: it never held one, or a moderator
// refused it, or the chain accepted it once approved, or it lapsed at its expiry.
const ErrNotHeld Error = "facts: no event held for review by that ID"

// HeldEvent is an event the store holds for review, as it came, for a moderator's decision.
type HeldEvent struct {
	// Raw is the event's JSON exactly as it came: the signed bytes the relay imports once a moderator approves it.
	Raw []byte
	// Reasons are every hold's reason, in the chain's order. The first is the answer its sender got.
	Reasons []nostr.Reason
	// At is when the relay took it: the time the chain held it at.
	At time.Time
}

// Approve records that a moderator approved the event held by id, and gives it back, its exact bytes for the relay to
// import. From then on Held answers false for it, and Approved true, until the chain accepts it, as the import brings
// it back; till then, approving it again gives it back again, so an import that a crash stopped is done again. It
// returns ErrNotHeld when the store holds no event by id, and the journal's error when the disk refused the approval,
// which then changes nothing.
func (s *Store) Approve(id string) (HeldEvent, error) {
	now := s.now()
	s.lock.Lock()
	defer s.lock.Unlock()
	held, found := s.state.held(id, now)
	switch {
	case !found:
		return HeldEvent{}, ErrNotHeld
	case !held.approved:
		if err := s.decide(line{Approved: id}); err != nil {
			return HeldEvent{}, err
		}
	}
	return held.event(), nil
}

// Reject records that a moderator refused the event held by id, approved or not, and gives it back, its exact bytes
// for the evidence; the store keeps nothing more of it, and the ban list refuses it from then on, once the moderators
// ban it there. It returns ErrNotHeld when the store holds no event by id, and the journal's error when the disk
// refused the refusal, which then changes nothing.
func (s *Store) Reject(id string) (HeldEvent, error) {
	now := s.now()
	s.lock.Lock()
	defer s.lock.Unlock()
	held, found := s.state.held(id, now)
	if !found {
		return HeldEvent{}, ErrNotHeld
	}
	if err := s.decide(line{Forget: []string{id}}); err != nil {
		return HeldEvent{}, err
	}
	return held.event(), nil
}

// Approved reports whether a moderator approved the event held by id, which the chain hasn't accepted since, and
// which hasn't lapsed at its expiry on the store's clock.
func (s *Store) Approved(id string) bool {
	now := s.now()
	s.lock.Lock()
	defer s.lock.Unlock()
	held, found := s.state.held(id, now)
	return found && held.approved
}

// HeldAt reports whether the relay holds a version of a for review: one awaiting a moderator's decision, which Held
// gives a reason for, or one a moderator approved, awaiting its import, which Approved reports.
func (s *Store) HeldAt(a nostr.Address) bool {
	now := s.now()
	s.lock.Lock()
	defer s.lock.Unlock()
	for _, id := range s.state.versions[a] {
		if held, found := s.state.held(id, now); found && (held.approved || len(held.reasons) > 0) {
			return true
		}
	}
	return false
}

// event is the held event as a moderator gets it: a copy, which changes nothing the store keeps.
func (h hold) event() HeldEvent {
	return HeldEvent{Raw: slices.Clone(h.raw), Reasons: slices.Clone(h.reasons), At: h.at}
}
