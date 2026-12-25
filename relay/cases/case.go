package cases

import (
	"encoding/json"
	"slices"
	"strconv"
	"time"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Case is one matter an operator must answer: what it is, what it's about, the clock it runs on, and every state it
// has been in. Its fields hold no personal data: the reporter and the evidence are references into a sealed store.
// Its JSON is ParseCase's; MarshalJSON writes it, and UnmarshalJSON reads it as ParseCase does, whichever encoder or
// decoder asks.
type Case struct {
	// ID is the case's raw identifier: the report's ID as the reporter's device made it, for a report, or one the
	// operator makes, as one of the relay's own modules does under the prefix reserved for it (IsReservedID). It's 1
	// to 128 bytes of UTF-8, compared as it is, and never shown: people quote the ticket number worked out from it.
	ID string
	// Kind is what the case is.
	Kind Kind
	// Subject is what the case is about; its zero value when it's about nothing one value names, as an incident may
	// be. A report always names one.
	Subject Subject
	// Reason is the ID of the reason, in the operator's catalogue, the case was opened for; empty when it gives none.
	// A report always gives one.
	Reason string
	// Class is the clock class the case runs on, as the operator's Table names it; empty for none.
	Class string
	// Reporter references, in the sealed store, how to reach the person who opened the case; empty when they
	// left no way, or chose to stay unknown.
	Reporter SealedRef
	// Evidence references, in the sealed store, what the case was given to show its point; nil when it has none.
	Evidence []SealedRef
	// Due is when the case's clock says it must be acknowledged and resolved, as its class's Clock gave them when
	// it opened, so a later table moves no promise already made.
	Due Due
	// Trail is every state the case has been in, the earliest first, each with the time it moved there: the first
	// is received, when it opened, and the last is where it stands.
	Trail []Step
}

// Kind is what a case is: a report about something an author posted, a grievance about the service, a data-rights
// request, an order from an authority, an appeal, or an incident the operator records. An appeal against a decision
// one of the operator's cases holds moves that case back to reviewing; a case of kind Appeal is one that arrives on
// its own, without such a case.
type Kind string

// The six kinds of a case.
const (
	// Report is a person's report about something an author posted.
	Report Kind = "report"
	// Grievance is a complaint about the service itself.
	Grievance Kind = "grievance"
	// Rights is a request about a person's own data: to see, correct or erase it.
	Rights Kind = "rights"
	// Order is an order from a court or an authority.
	Order Kind = "order"
	// Appeal is a request to look again at a decision, arriving as a case of its own.
	Appeal Kind = "appeal"
	// Incident is an event the operator records, such as a breach.
	Incident Kind = "incident"
)

// isKnown reports whether the kind is one of the six.
func (k Kind) isKnown() bool {
	switch k {
	case Report, Grievance, Rights, Order, Appeal, Incident:
		return true
	}
	return false
}

// Subject is what a case is about: one event, one address (every version of a replaceable or addressable event),
// one blob or one key.
type Subject struct {
	// Type is what Value names.
	Type SubjectType
	// Value is an event's ID, a blob's SHA-256 or a key, each as 64 lowercase hex digits, or an address as
	// kind:pubkey:d.
	Value string
}

// SubjectType is what a subject names.
type SubjectType string

// The four types of a subject.
const (
	// SubjectEvent names one event, by its ID.
	SubjectEvent SubjectType = "event"
	// SubjectAddress names every version of a replaceable or addressable event, by its address.
	SubjectAddress SubjectType = "address"
	// SubjectBlob names a blob, such as a photo, by its SHA-256.
	SubjectBlob SubjectType = "blob"
	// SubjectKey names an author, by their public key.
	SubjectKey SubjectType = "key"
)

// isKnown reports whether the type is one of the four.
func (t SubjectType) isKnown() bool {
	switch t {
	case SubjectEvent, SubjectAddress, SubjectBlob, SubjectKey:
		return true
	}
	return false
}

// names reports whether value is of the type: 64 lowercase hex digits, or for an address, one ParseAddress reads.
func (t SubjectType) names(value string) bool {
	if t == SubjectAddress {
		_, err := nostr.ParseAddress(value)
		return err == nil
	}
	return isLowercaseHex(value, 64)
}

// SealedRef references material a sealed store keeps, such as a reporter's contact or a piece of evidence: never the
// material itself. It's 1 to 128 ASCII letters, digits, and - _ . or :, as the store makes it, so it can't carry a
// contact or a message by mistake.
type SealedRef string

// isValid reports whether the reference is 1 to 128 of the bytes a reference may hold.
func (r SealedRef) isValid() bool {
	return isPlainName(string(r))
}

// WithEvidence is c with refs added to its evidence, as material sealed for it after it opened: each reference it
// doesn't hold yet, after those it holds, in the order given, in a copy that shares no evidence with c, leaving c as
// it was. It returns BadRef, and no case, for a reference that isn't 1 to 128 ASCII letters, digits, and - _ . or :.
func (c Case) WithEvidence(refs ...SealedRef) (Case, error) {
	evidence := slices.Clone(c.Evidence)
	for _, ref := range refs {
		if !ref.isValid() {
			return Case{}, BadRef
		}
		if !slices.Contains(evidence, ref) {
			evidence = append(evidence, ref)
		}
	}
	c.Evidence = evidence
	return c, nil
}

// Due is when a case must be acknowledged and resolved. A zero time is no promise.
type Due struct {
	// Acknowledge is when the operator must have acknowledged the case.
	Acknowledge time.Time
	// Resolve is when the operator must have decided it.
	Resolve time.Time
}

// Step is one state in a case's trail, and when the case moved there.
type Step struct {
	// State is the state the case moved to.
	State State
	// At is when it moved there.
	At time.Time
}

// Opened is when the case opened: its trail's first step's time, or the zero time for a case with no trail.
func (c Case) Opened() time.Time {
	if len(c.Trail) == 0 {
		return time.Time{}
	}
	return c.Trail[0].At
}

// State is where the case stands: its trail's last step's state, or none for a case with no trail.
func (c Case) State() State {
	if len(c.Trail) == 0 {
		return ""
	}
	return c.Trail[len(c.Trail)-1].State
}

// ParseCase reads raw, one JSON object, as a case, strictly. Its keys are id, kind and trail, which every case gives,
// and subject, reason, class, reporter, evidence and due, which it leaves out when it has none, and which a report
// gives subject and reason of; an optional key given as null reads as left out. A subject is {"type", "value"}, due
// is {"acknowledge", "resolve"} with one or both, and the trail is a list of {"state", "at"}; times are whole seconds
// since 1970. It refuses an ID, a reason or a class that isn't 1 to 128 bytes of UTF-8; a kind, a state or a
// subject's type it doesn't know; a subject's value that isn't of its type; a reference that isn't one; a due time no
// later than the case opened; and a trail that doesn't open received, takes a step the states don't allow, or steps
// back in time. A refusal is a strict.Errors: strict's own, for a document it refuses, or else this package's
// problems, each at its path, within the bounds a strict.Collector keeps.
func ParseCase(raw []byte) (Case, error) {
	var wire wireCase
	if err := strict.Decode(raw, &wire); err != nil {
		return Case{}, err
	}
	var refusals strict.Collector
	wire.check(&refusals)
	if err := refusals.Err(); err != nil {
		return Case{}, err
	}
	return wire.value(), nil
}

// MarshalJSON writes the case as ParseCase reads it, its times in UTC and kept to the second. It refuses, with
// ParseCase's strict.Errors, a case ParseCase would refuse, so nothing writes a case that can't be read back.
func (c Case) MarshalJSON() ([]byte, error) {
	wire := wireOf(c)
	var refusals strict.Collector
	wire.check(&refusals)
	if err := refusals.Err(); err != nil {
		return nil, err
	}
	return json.Marshal(wire)
}

// UnmarshalJSON reads raw as ParseCase does, so no decoder takes a case ParseCase refuses: strict gives each of its
// refusals at its path under the case's, as in $.case.trail[1].state.
func (c *Case) UnmarshalJSON(raw []byte) error {
	parsed, err := ParseCase(raw)
	if err != nil {
		return err
	}
	*c = parsed
	return nil
}

// wireCase is a case as its JSON holds it: a key left out, or given as null, stays nil, and times are seconds.
type wireCase struct {
	ID       *string      `json:"id,omitempty"`
	Kind     *Kind        `json:"kind,omitempty"`
	Subject  *wireSubject `json:"subject,omitempty"`
	Reason   *string      `json:"reason,omitempty"`
	Class    *string      `json:"class,omitempty"`
	Reporter *SealedRef   `json:"reporter,omitempty"`
	Evidence *[]SealedRef `json:"evidence,omitempty"`
	Due      *wireDue     `json:"due,omitempty"`
	Trail    *[]wireStep  `json:"trail,omitempty"`
}

// wireSubject is a subject as its JSON holds it.
type wireSubject struct {
	Type  *SubjectType `json:"type,omitempty"`
	Value *string      `json:"value,omitempty"`
}

// wireDue is a case's due times as its JSON holds them.
type wireDue struct {
	Acknowledge *int64 `json:"acknowledge,omitempty"`
	Resolve     *int64 `json:"resolve,omitempty"`
}

// wireStep is a trail's step as its JSON holds it.
type wireStep struct {
	State *State `json:"state,omitempty"`
	At    *int64 `json:"at,omitempty"`
}

// wireOf is the case as its JSON holds it: an empty value is a key left out.
func wireOf(c Case) wireCase {
	var wire wireCase
	wire.ID = present(c.ID)
	wire.Kind = present(c.Kind)
	if c.Subject != (Subject{}) {
		wire.Subject = &wireSubject{Type: present(c.Subject.Type), Value: present(c.Subject.Value)}
	}
	wire.Reason = present(c.Reason)
	wire.Class = present(c.Class)
	wire.Reporter = present(c.Reporter)
	if len(c.Evidence) > 0 {
		evidence := append([]SealedRef(nil), c.Evidence...)
		wire.Evidence = &evidence
	}
	if !c.Due.Acknowledge.IsZero() || !c.Due.Resolve.IsZero() {
		wire.Due = &wireDue{Acknowledge: seconds(c.Due.Acknowledge), Resolve: seconds(c.Due.Resolve)}
	}
	if len(c.Trail) > 0 {
		trail := make([]wireStep, len(c.Trail))
		for index, step := range c.Trail {
			trail[index] = wireStep{State: present(step.State), At: seconds(step.At)}
		}
		wire.Trail = &trail
	}
	return wire
}

// present is a pointer to value, or nil for an empty one.
func present[T ~string](value T) *T {
	if value == "" {
		return nil
	}
	return &value
}

// seconds is a pointer to t's seconds since 1970, or nil for the zero time.
func seconds(t time.Time) *int64 {
	if t.IsZero() {
		return nil
	}
	s := t.Unix()
	return &s
}

// check refuses what the case breaks, at each value's path, in the order of a case's keys.
func (w wireCase) check(refusals *strict.Collector) {
	opened, hasOpened := w.opened()
	if w.ID == nil {
		refusals.Refuse("$.id", NoValue)
	} else if !isIdentifier(*w.ID) {
		refusals.Refuse("$.id", BadIdentifier)
	}
	if w.Kind == nil {
		refusals.Refuse("$.kind", NoValue)
	} else if !w.Kind.isKnown() {
		refusals.Refuse("$.kind", BadKind)
	}
	isReport := w.Kind != nil && *w.Kind == Report
	if w.Subject != nil {
		w.Subject.check(refusals)
	} else if isReport {
		refusals.Refuse("$.subject", NoValue)
	}
	if w.Reason != nil && !isIdentifier(*w.Reason) {
		refusals.Refuse("$.reason", BadIdentifier)
	} else if w.Reason == nil && isReport {
		refusals.Refuse("$.reason", NoValue)
	}
	if w.Class != nil && !isIdentifier(*w.Class) {
		refusals.Refuse("$.class", BadIdentifier)
	}
	if w.Reporter != nil && !w.Reporter.isValid() {
		refusals.Refuse("$.reporter", BadRef)
	}
	if w.Evidence != nil {
		if len(*w.Evidence) == 0 {
			refusals.Refuse("$.evidence", NoValue)
		}
		for index, ref := range *w.Evidence {
			if refusals.IsFull() {
				break
			}
			if !ref.isValid() {
				refusals.Refuse("$.evidence["+strconv.Itoa(index)+"]", BadRef)
			}
		}
	}
	if w.Due != nil {
		if w.Due.Acknowledge == nil && w.Due.Resolve == nil {
			refusals.Refuse("$.due", NoValue)
		}
		checkDue(refusals, "$.due.acknowledge", w.Due.Acknowledge, opened, hasOpened)
		checkDue(refusals, "$.due.resolve", w.Due.Resolve, opened, hasOpened)
	}
	w.checkTrail(refusals)
}

// opened is the time of the trail's first step, when it gives one a case may hold.
func (w wireCase) opened() (int64, bool) {
	if w.Trail == nil || len(*w.Trail) == 0 || (*w.Trail)[0].At == nil || !isTime(*(*w.Trail)[0].At) {
		return 0, false
	}
	return *(*w.Trail)[0].At, true
}

// check refuses a subject with no type or value, of a type it doesn't know, or whose value isn't of its type.
func (s wireSubject) check(refusals *strict.Collector) {
	switch {
	case s.Type == nil:
		refusals.Refuse("$.subject.type", NoValue)
	case !s.Type.isKnown():
		refusals.Refuse("$.subject.type", BadSubject)
	}
	switch {
	case s.Value == nil:
		refusals.Refuse("$.subject.value", NoValue)
	case s.Type != nil && s.Type.isKnown() && !s.Type.names(*s.Value):
		refusals.Refuse("$.subject.value", BadSubject)
	}
}

// checkDue refuses a due time that isn't a time a case holds, or that's no later than the case opened.
func checkDue(refusals *strict.Collector, path string, due *int64, opened int64, hasOpened bool) {
	switch {
	case due == nil:
	case !isTime(*due):
		refusals.Refuse(path, BadTime)
	case hasOpened && *due <= opened:
		refusals.Refuse(path, BadDue)
	}
}

// checkTrail refuses a trail with no steps, a step with no state or time or with one it doesn't know, a trail that
// doesn't open received, a step CanMove refuses from the one before, and a step earlier than the one before. A step
// it refuses isn't compared with the next.
func (w wireCase) checkTrail(refusals *strict.Collector) {
	if w.Trail == nil || len(*w.Trail) == 0 {
		refusals.Refuse("$.trail", NoValue)
		return
	}
	var before *Step // the step before, when it holds a state and a time; nil when it doesn't
	for index, step := range *w.Trail {
		if refusals.IsFull() {
			break
		}
		path := "$.trail[" + strconv.Itoa(index) + "]"
		isState, isTimed := step.State != nil && step.State.isKnown(), step.At != nil && isTime(*step.At)
		switch {
		case step.State == nil:
			refusals.Refuse(path+".state", NoValue)
		case !isState:
			refusals.Refuse(path+".state", BadState)
		case index == 0 && *step.State != Received, before != nil && !CanMove(before.State, *step.State):
			refusals.Refuse(path+".state", NotAMove)
		}
		switch {
		case step.At == nil:
			refusals.Refuse(path+".at", NoValue)
		case !isTimed:
			refusals.Refuse(path+".at", BadTime)
		case before != nil && timeOf(step.At).Before(before.At):
			refusals.Refuse(path+".at", EarlierStep)
		}
		before = nil
		if isState && isTimed {
			before = &Step{State: *step.State, At: timeOf(step.At)}
		}
	}
}

// value is the case a checked wireCase holds, its times in UTC.
func (w wireCase) value() Case {
	c := Case{ID: *w.ID, Kind: *w.Kind}
	if w.Subject != nil {
		c.Subject = Subject{Type: *w.Subject.Type, Value: *w.Subject.Value}
	}
	c.Reason = valueOf(w.Reason)
	c.Class = valueOf(w.Class)
	c.Reporter = valueOf(w.Reporter)
	if w.Evidence != nil {
		c.Evidence = *w.Evidence
	}
	if w.Due != nil {
		c.Due = Due{Acknowledge: timeOf(w.Due.Acknowledge), Resolve: timeOf(w.Due.Resolve)}
	}
	c.Trail = make([]Step, len(*w.Trail))
	for index, step := range *w.Trail {
		c.Trail[index] = Step{State: *step.State, At: timeOf(step.At)}
	}
	return c
}

// valueOf is what value points to, or the empty value for nil.
func valueOf[T ~string](value *T) T {
	if value == nil {
		return ""
	}
	return *value
}

// timeOf is the time seconds since 1970 gives, in UTC, or the zero time for nil.
func timeOf(seconds *int64) time.Time {
	if seconds == nil {
		return time.Time{}
	}
	return time.Unix(*seconds, 0).UTC()
}

// largestTime is 2^53 − 1, the largest number of seconds every JSON reader holds exactly, as Nostr's dates are.
const largestTime = 1<<53 - 1

// isTime reports whether seconds is a time a case holds: from 1970 to 2^53 − 1 seconds after.
func isTime(seconds int64) bool {
	return seconds >= 0 && seconds <= largestTime
}

// isIdentifier reports whether text is 1 to 128 bytes of UTF-8, as an ID, a reason and a class are.
func isIdentifier(text string) bool {
	return len(text) > 0 && len(text) <= 128 && utf8.ValidString(text)
}

// isPlainName reports whether text is 1 to 128 ASCII letters, digits, and - _ . or :, as a sealed reference and a
// recipient are: no space or @, so it can't carry a contact, an address or a message by mistake.
func isPlainName(text string) bool {
	if len(text) == 0 || len(text) > 128 {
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

// isLowercaseHex reports whether text is exactly length lowercase hex digits.
func isLowercaseHex(text string, length int) bool {
	if len(text) != length {
		return false
	}
	for _, c := range []byte(text) {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}
