package cases

// State is where a case stands. A case opens received; the operator acknowledges it, may hold what it's about
// while it looks, reviews it and decides it, and closes it once nothing more will happen.
type State string

// The six states of a case.
const (
	// Received is a case the operator has, and hasn't yet acknowledged.
	Received State = "received"
	// Acknowledged is a case the operator has told its reporter it has.
	Acknowledged State = "acknowledged"
	// Held is a case whose subject is held out of sight until it's decided.
	Held State = "held"
	// Reviewing is a case someone is looking at.
	Reviewing State = "reviewing"
	// Decided is a case the operator has decided.
	Decided State = "decided"
	// Closed is a case done with: nothing more will happen.
	Closed State = "closed"
)

// isKnown reports whether the state is one of the six.
func (s State) isKnown() bool {
	switch s {
	case Received, Acknowledged, Held, Reviewing, Decided, Closed:
		return true
	}
	return false
}
