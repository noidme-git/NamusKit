package casejournal

import (
	"cmp"
	"maps"
	"slices"

	"github.com/noidme-git/NamusKit/relay/cases"
)

// Query asks for the cases that match every field it gives, as for a queue of cases in one state, or the cases about
// one offender; the zero Query matches every case.
type Query struct {
	// State is where the cases stand.
	State cases.State
	// Class is the clock class the cases run on.
	Class string
	// Owner is a key among the cases' traced owners.
	Owner string
	// Device is a device among the cases' traced devices.
	Device string
	// Blob is the SHA-256 of a blob, such as a photo, among the cases' traced blobs.
	Blob string
	// Queues are the staff queues the cases may be in (CaseFile.Queue), "" for the general queue; none for every
	// queue. So Queues: []string{""} asks for the general queue alone, which leaves out the cases referred to a queue
	// only some staff see, and Queues: []string{"", "queue.officer"} for the general queue and the officers'.
	Queues []string
}

// Query gives the cases q matches, the earliest opened first and, of cases opened at one time, in the order of
// their ticket numbers; nil when none does. It finds the cases by an owner, a device or a blob in the index of their
// traces, without reading every case.
func (s *Store) Query(q Query) []CaseFile {
	s.lock.RLock()
	defer s.lock.RUnlock()
	found := s.index.matching(q)
	slices.SortFunc(found, func(a, b CaseFile) int {
		return cmp.Or(a.Case.Opened().Compare(b.Case.Opened()), cmp.Compare(a.Number.String(), b.Number.String()))
	})
	return found
}

// matching is a copy of each case file q matches, in no order; nil when none does. It finds the cases by an owner, a
// device or a blob in the index of their traces, without reading every case.
func (x *index) matching(q Query) []CaseFile {
	var found []CaseFile
	for _, file := range x.candidates(q) {
		if q.matches(file) {
			found = append(found, file.clone())
		}
	}
	return found
}

// candidates is the case files q may match: those with its owner, its device or its blob, the first it gives, or
// every case when it gives none.
func (x *index) candidates(q Query) []CaseFile {
	var at trace
	switch {
	case q.Owner != "":
		at = trace{traceOwner, q.Owner}
	case q.Device != "":
		at = trace{traceDevice, q.Device}
	case q.Blob != "":
		at = trace{traceBlob, q.Blob}
	default:
		return slices.Collect(maps.Values(x.files))
	}
	var files []CaseFile
	for number := range x.traced[at] {
		files = append(files, x.files[number])
	}
	return files
}

// matches reports whether file matches every field q gives.
func (q Query) matches(file CaseFile) bool {
	return (q.State == "" || file.Case.State() == q.State) &&
		(q.Class == "" || file.Case.Class == q.Class) &&
		(q.Owner == "" || slices.Contains(file.Traces.Owners, q.Owner)) &&
		(q.Device == "" || slices.Contains(file.Traces.Devices, q.Device)) &&
		(q.Blob == "" || slices.Contains(file.Traces.Blobs, q.Blob)) &&
		(len(q.Queues) == 0 || slices.Contains(q.Queues, file.Queue))
}
