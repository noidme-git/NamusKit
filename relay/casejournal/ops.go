package casejournal

import (
	"github.com/noidme-git/NamusKit/relay/cases"
)

// Actor is who makes a change to a case: a member of staff, by the identity the operator's access system gives them,
// such as "staff:7f3a", or one of the operator's modules, such as "system:auto-hold". It's 1 to 128 ASCII letters,
// digits, and - _ . or :, so it names an identity, never a person's name or address.
type Actor string

// isValid reports whether the actor is 1 to 128 of the bytes an actor may hold.
func (a Actor) isValid() bool {
	if len(a) == 0 || len(a) > 128 {
		return false
	}
	for _, c := range []byte(a) {
		isLetter := c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z'
		if !isLetter && (c < '0' || c > '9') && c != '-' && c != '_' && c != '.' && c != ':' {
			return false
		}
	}
	return true
}

// Op is a change Apply makes to a case: Move or Shred. The zero Op is none, which Apply refuses.
type Op struct {
	name string
	to   cases.State
}

// Move is the op that moves a case to the state to, as cases.Case.Move allows, at the time Apply writes it.
func Move(to cases.State) Op {
	return Op{name: opMove, to: to}
}

// Shred is the op that records that the case's material in the sealed store, its reporter's contact and its
// evidence, has been shredded: the case keeps no reference to them from then on, and the store refuses to shred it
// again (ErrShredded). The sealed store shreds the material, by deleting the case's data key; the program applies
// Shred once it has, so the journal never says material is gone that isn't. The lines written before keep the
// references they hold, which name nothing once the key is gone, so the journal still checks.
func Shred() Op {
	return Op{name: opShred}
}

// moveData is a move's data.
type moveData struct {
	To cases.State `json:"to"`
}

// data is the op's data, as its line holds it.
func (o Op) data() ([]byte, error) {
	switch o.name {
	case opMove:
		return encode(moveData{To: o.to})
	case opShred:
		return nil, nil
	}
	return nil, ErrNoOp
}
