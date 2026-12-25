package casejournal

import (
	"slices"
	"strings"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// ErrTrace is traces Trace refuses: none at all, more than 64 values of one kind, or a value that isn't 64
// lowercase hex digits.
const ErrTrace Error = "casejournal: not traces: 1 to 64 values of a kind, each 64 lowercase hex digits"

// ErrQueue is a staff queue Refer refuses: a name that isn't empty, for the general queue, or 1 to 128 ASCII letters,
// digits, and - _ . or :.
const ErrQueue Error = "casejournal: not a staff queue: empty for the general queue, or 1 to 128 ASCII letters, " +
	"digits, and - _ . or :"

// ErrEvidence is evidence Evidence refuses: no reference, more than 64, or one that isn't 1 to 128 ASCII letters,
// digits, and - _ . or :.
const ErrEvidence Error = "casejournal: not evidence: 1 to 64 references into the sealed store, each 1 to 128 ASCII " +
	"letters, digits, and - _ . or :"

// mostTraces is the most values of one kind a Trace op adds.
const mostTraces = 64

// mostEvidence is the most references an Evidence op adds.
const mostEvidence = 64

// mostName is the most bytes in a name: an actor's, with its kind, or a staff queue's.
const mostName = 128

// Actor is who makes a change to a case: a member of staff, as "staff:" and the identity the operator's access system
// gives them, such as "staff:7f3a", or one of the operator's modules, as "system:" and its name, such as
// "system:auto-hold". The identity or the name is ASCII letters, digits, and - _ . or :, and the actor 128 bytes at
// most, so it names an identity, never a person's name or address, and each line says whether a person or a module
// made its change. The store's own lines, its checkpoints and snapshots, are by "system:journal", and no change is.
type Actor string

// The prefixes of the two kinds of actor.
const (
	staffPrefix  = "staff:"
	modulePrefix = "system:"
)

// isValid reports whether the actor is a member of staff or a module, by a name of the bytes a name may hold, 128
// bytes in all at most.
func (a Actor) isValid() bool {
	name, isStaff := strings.CutPrefix(string(a), staffPrefix)
	if !isStaff {
		var isModule bool
		if name, isModule = strings.CutPrefix(string(a), modulePrefix); !isModule {
			return false
		}
	}
	return isPlainName(name, mostName-(len(a)-len(name)))
}

// IsStaff reports whether the actor is a member of staff by an identity the rule takes: "staff:" and ASCII letters,
// digits, and - _ . or :, 128 bytes in all at most. A program that names a member itself, as a session for one does,
// checks the name with it before it gives the store a change by them.
func (a Actor) IsStaff() bool {
	return strings.HasPrefix(string(a), staffPrefix) && a.isValid()
}

// isPlainName reports whether text is 1 to most bytes, each an ASCII letter, a digit, or - _ . or :, so it names
// something and can't carry an address or a message.
func isPlainName(text string, most int) bool {
	if text == "" || len(text) > most {
		return false
	}
	for _, c := range []byte(text) {
		isLetter := c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z'
		if !isLetter && (c < '0' || c > '9') && c != '-' && c != '_' && c != '.' && c != ':' {
			return false
		}
	}
	return true
}

// isStaffQueue reports whether name is a staff queue: empty, for the general queue, or a name of at most 128 bytes.
func isStaffQueue(name string) bool {
	return name == "" || isPlainName(name, mostName)
}

// mayChange reports whether a change to a case may be by the actor: an actor, and not the journal's own, which
// writes the store's own lines alone.
func (a Actor) mayChange() bool {
	return a.isValid() && a != journalActor
}

// Op is a change Apply makes to a case: Move, Trace, Shred, Refer or Evidence. The zero Op is none, which Apply
// refuses.
type Op struct {
	name   string
	to     cases.State
	traces Traces
	queue  string
	refs   []cases.SealedRef
}

// Move is the op that moves a case to the state to, as cases.Case.Move allows, at the time Apply writes it.
func Move(to cases.State) Op {
	return Op{name: opMove, to: to}
}

// Trace is the op that adds traces to a case, so the cases about one offender find each other: each value the case
// doesn't have yet, after those it has, in the order given. It's refused, with ErrTrace, for traces with no value, more
// than 64 values of one kind, or a value that isn't 64 lowercase hex digits.
func Trace(t Traces) Op {
	return Op{name: opTrace, traces: t}
}

// Shred is the op that records that the case's material in the sealed store, its reporter's contact and its
// evidence, has been shredded: the case keeps no reference to them from then on, and the store refuses to shred it
// again (ErrShredded) until Evidence gives it material again. The sealed store shreds the material, by deleting the
// case's data key; the program applies Shred once it has, so the journal never says material is gone that isn't. The
// lines written before keep the references they hold, which name nothing once the key is gone, so the journal still
// checks.
func Shred() Op {
	return Op{name: opShred}
}

// Refer is the op that refers a case to the staff queue named queue, or to the general queue, where every case opens,
// for an empty name, so the queue gives each case under the staff queue it's in (CaseFile.Queue). A staff queue is the
// operator's: a name it gives a part of its queue, such as one only some of its staff see, as an automatic hold
// names one for the cases it holds. It's refused, with ErrQueue, for a name that isn't empty or 1 to 128 ASCII
// letters, digits, and - _ . or :, so a name can't carry an address or a message; and with ErrInQueue, for the queue
// the case is in already. A case keeps its staff queue whatever its state, so a decided case appealed comes back to
// the queue it was in.
func Refer(queue string) Op {
	return Op{name: opRefer, queue: queue}
}

// Evidence is the op that adds refs, references into the operator's sealed store, to a case's evidence: material
// the program sealed for the case after it opened, such as what a takedown seals of what it removes. It adds each
// reference the case doesn't hold yet, after those it holds, in the order given (cases.Case.WithEvidence). A case
// whose material was shredded holds material again, so it's no longer shredded, and Shred records it once that's
// gone too. It's refused, with ErrEvidence, for no reference, more than 64, or one that isn't 1 to 128 ASCII letters,
// digits, and - _ . or :.
func Evidence(refs ...cases.SealedRef) Op {
	return Op{name: opEvidence, refs: refs}
}

// moveData is a move's data.
type moveData struct {
	To cases.State `json:"to"`
}

// referData is a referral's data. Its queue is always given, empty for the general queue, so a line without it is
// none the store writes.
type referData struct {
	Queue *string `json:"queue"`
}

// evidenceData is the data of an op that adds evidence: the references it adds, 1 to 64 of them.
type evidenceData struct {
	Refs []cases.SealedRef `json:"refs"`
}

// data is the op's data, as its line holds it.
func (o Op) data() ([]byte, error) {
	switch o.name {
	case opMove:
		return encode(moveData{To: o.to})
	case opTrace:
		if !o.traces.isValid(mostTraces) {
			return nil, ErrTrace
		}
		return encode(o.traces)
	case opShred:
		return nil, nil
	case opRefer:
		if !isStaffQueue(o.queue) {
			return nil, ErrQueue
		}
		return encode(referData{Queue: &o.queue})
	case opEvidence:
		if len(o.refs) == 0 || len(o.refs) > mostEvidence {
			return nil, ErrEvidence
		}
		return encode(evidenceData{Refs: o.refs})
	}
	return nil, ErrNoOp
}

// Traces are what a case's subject is known by beyond its own value, so the cases about one offender find each
// other: the keys that own it, the devices it came from and the blobs it holds. Each value is 64 lowercase hex
// digits, and none is personal data in clear: a key is public, a device is the keyed hash package bans makes of its
// ID, and a blob is its SHA-256.
type Traces struct {
	// Owners are the public keys of the subject's authors.
	Owners []string `json:"owners,omitempty"`
	// Devices are the devices the subject came from, each as bans.DeviceValue makes it.
	Devices []string `json:"devices,omitempty"`
	// Blobs are the SHA-256 of the blobs the subject holds, such as its photos.
	Blobs []string `json:"blobs,omitempty"`
}

// tracesOf is the traces a subject gives by itself: a key owns itself, an address names its author, and a blob is
// its own hash. An event gives none: its author isn't in its ID.
func tracesOf(subject cases.Subject) Traces {
	switch subject.Type {
	case cases.SubjectKey:
		return Traces{Owners: []string{subject.Value}}
	case cases.SubjectAddress:
		if address, err := nostr.ParseAddress(subject.Value); err == nil {
			return Traces{Owners: []string{address.PubKey}}
		}
	case cases.SubjectBlob:
		return Traces{Blobs: []string{subject.Value}}
	}
	return Traces{}
}

// isValid reports whether the traces hold a value, at most most of each kind when most is above zero, each 64
// lowercase hex digits.
func (t Traces) isValid(most int) bool {
	count := 0
	for _, values := range [][]string{t.Owners, t.Devices, t.Blobs} {
		if most > 0 && len(values) > most {
			return false
		}
		for _, value := range values {
			if !isHash(value) {
				return false
			}
		}
		count += len(values)
	}
	return count > 0
}

// merged is t with each value of more it doesn't have added after its own, in more's order, sharing nothing with
// either.
func (t Traces) merged(more Traces) Traces {
	add := func(values, more []string) []string {
		values = slices.Clone(values)
		for _, value := range more {
			if !slices.Contains(values, value) {
				values = append(values, value)
			}
		}
		return values
	}
	return Traces{Owners: add(t.Owners, more.Owners), Devices: add(t.Devices, more.Devices),
		Blobs: add(t.Blobs, more.Blobs)}
}

// isEmpty reports whether the traces hold no value.
func (t Traces) isEmpty() bool {
	return len(t.Owners) == 0 && len(t.Devices) == 0 && len(t.Blobs) == 0
}
