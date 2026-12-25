package plans

import (
	"encoding/json"
	"errors"
	"net/url"
	"slices"
	"strconv"
	"time"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Kind is what a step does. Every step is idempotent: run twice, it leaves what it left once, so an executor that
// stops part way runs it again.
type Kind string

// The kinds of step, in the order Kinds lists them.
const (
	// KindSeal copies what it names into the evidence store, sealed for its ticket's case: events by ID, every
	// version at an address, every event by a key, every gift wrap (NIP-59) tagged to a key, and blobs by hash, from
	// wherever the instance keeps them (the relay, the hold store or the blob server), so a later step can remove
	// them. It reads each store directly, past the bans a plan writes before it, never through the gate or the blob
	// server's public reads, which refuse what's banned. A plan names blobs in one only on an instance with a blob
	// server.
	KindSeal Kind = "seal"
	// KindDeny appends its bans to the ban list: the policy refuses, the gate doesn't serve, the blob server refuses
	// and search drops what they name, a copy sent again too.
	KindDeny Kind = "deny"
	// KindUndeny appends a lift of each of its bans, ending the ban of that value made before it.
	KindUndeny Kind = "undeny"
	// KindHold copies the events it names, by ID, from the relay into the policy's hold store, where each waits,
	// byte for byte, for a decision.
	KindHold Kind = "hold"
	// KindRelease removes the events it names, by ID, from the hold store.
	KindRelease Kind = "release"
	// KindImport puts the events it names, by ID, into the relay byte for byte as the hold store keeps them, so each
	// stays its author's, signed as they signed it.
	KindImport Kind = "import"
	// KindDeleteEvents deletes from the relay the events it names: by ID; every version at an address; every event
	// by a key; and every gift wrap (NIP-59) tagged to a key. With an until, those by and to a key go only when dated
	// at or before it.
	KindDeleteEvents Kind = "delete-events"
	// KindDeleteBlobs deletes from the blob server the blobs it names by hash, and a key's ownership of every blob
	// it owns, uploaded at or before its until when it gives one; a blob goes once no key owns it.
	KindDeleteBlobs Kind = "delete-blobs"
	// KindPurgeCache purges the links it names from the cache in front of the blob server.
	KindPurgeCache Kind = "purge-cache"
	// KindEvict evicts from search what it names: events by ID, addresses, keys and blobs by hash.
	KindEvict Kind = "evict"
	// KindForget makes one module forget what it keeps of each key it names: the policy its quotas and its held
	// events, the push relay the passes bound to it.
	KindForget Kind = "forget"
	// KindLabel publishes the operator's public label (NIP-32, kind 1985) in its namespace on what it names: events
	// by ID, addresses and keys. A label says only removed, held or warning: never why.
	KindLabel Kind = "label"
	// KindUnlabel withdraws the operator's label it names from what it names, deleting the label events (NIP-09).
	KindUnlabel Kind = "unlabel"
	// KindNotifyAuthor tells each key it names, privately, the outcome of the plan's case, with its reason and
	// ticket.
	KindNotifyAuthor Kind = "notify-author"
	// KindNotifyReporter tells the plan's case's reporter, privately, its outcome.
	KindNotifyReporter Kind = "notify-reporter"
	// KindMove moves the plan's case to the state it names. It comes last, once every step before it has run, so
	// its time is when the decision was carried out, the proof a case's clock reads.
	KindMove Kind = "move"
)

// Kinds lists every kind of step: one set for every plan.
func Kinds() []Kind {
	return []Kind{KindSeal, KindDeny, KindUndeny, KindHold, KindRelease, KindImport, KindDeleteEvents,
		KindDeleteBlobs, KindPurgeCache, KindEvict, KindForget, KindLabel, KindUnlabel, KindNotifyAuthor,
		KindNotifyReporter, KindMove}
}

// Module is a module an instance may run beside its relay and its moderation worker, which every instance that runs
// a plan has. A plan leaves out a step for a module its instance doesn't run, so the step is skipped, not failed.
type Module string

// The modules a step may need.
const (
	// ModulePolicy is the write policy, with its quotas and its hold store.
	ModulePolicy Module = "policy"
	// ModuleSearch is the search relay.
	ModuleSearch Module = "search"
	// ModuleBlob is the blob server.
	ModuleBlob Module = "blob"
	// ModuleCache is a cache in front of the blob server, whose copies a purge removes.
	ModuleCache Module = "cache"
	// ModulePush is the push relay.
	ModulePush Module = "push"
)

// Label is an operator's public label on what its moderators decided. It says only what happened, coarsely, and
// never why: reasons travel only in private notices.
type Label string

// The public labels.
const (
	// LabelRemoved says the operator removed what it labels.
	LabelRemoved Label = "removed"
	// LabelHeld says the operator holds what it labels until it decides.
	LabelHeld Label = "held"
	// LabelWarning says what it labels shows with a warning.
	LabelWarning Label = "warning"
)

// Outcome is what a notice tells an author or a reporter happened.
type Outcome string

// The outcomes a notice tells.
const (
	// OutcomeRemoved is a subject taken down.
	OutcomeRemoved Outcome = "removed"
	// OutcomeHeld is a subject held until it's decided.
	OutcomeHeld Outcome = "held"
	// OutcomeApproved is a held subject approved, and put back.
	OutcomeApproved Outcome = "approved"
)

// Ban is one value a deny step bans, or an undeny step lifts, on the ban list (package bans).
type Ban struct {
	// Type is what the ban names.
	Type bans.Subject
	// Value is the one value of Type it names, written as the ban list writes it.
	Value string
	// At is when a key vanished, for a deny step's vanished ban, whose events dated before it are refused; zero for
	// every other ban, which the ban list dates when the step runs.
	At time.Time
}

// Step is one step of a plan: its kind, and the fields its kind takes. Its JSON is ParseStep's; MarshalJSON writes
// it, and UnmarshalJSON reads it as ParseStep does, whichever encoder or decoder asks.
//
// Each kind takes these fields, and refuses the others:
//
//	seal             ticket, and one or more of events, addresses, keys, wrapsTo and blobs
//	deny, undeny     bans
//	hold, release    events
//	import           events
//	delete-events    one or more of events, addresses, keys and wrapsTo; until, with keys or wrapsTo alone
//	delete-blobs     blobs or keys; until, with keys alone
//	purge-cache      urls
//	evict            one or more of events, addresses, keys and blobs
//	forget           module, policy or push, and keys
//	label, unlabel   label, namespace, and one or more of events, addresses and keys
//	notify-author    outcome and keys
//	notify-reporter  outcome
//	move             to, held or decided
type Step struct {
	// Kind is what the step does.
	Kind Kind
	// Ticket is the ticket number of the case a seal step seals for, as cases.TicketNumber writes it.
	Ticket string
	// Module is the module a forget step makes forget.
	Module Module
	// Label is the public label a label or unlabel step publishes or withdraws.
	Label Label
	// Namespace is the label's namespace (NIP-32's L), the operator's.
	Namespace string
	// Outcome is what a notice tells.
	Outcome Outcome
	// To is where a move step leaves the plan's case.
	To cases.State
	// Events are events, by ID, as 64 lowercase hex digits.
	Events []string
	// Addresses are addresses, kind:pubkey:d, each every version of the event at it.
	Addresses []string
	// Keys are public keys, as 64 lowercase hex digits: whose events, blobs or state a step acts on, or whom a
	// notice goes to.
	Keys []string
	// WrapsTo are public keys whose incoming gift wraps a seal step seals, or a delete-events step deletes.
	WrapsTo []string
	// Blobs are blobs, by SHA-256, as 64 lowercase hex digits.
	Blobs []string
	// URLs are the links a purge-cache step purges.
	URLs []string
	// Until bounds by date what a step's keys select, kept to the second; zero for no bound.
	Until time.Time
	// Bans are what a deny step bans or an undeny step lifts.
	Bans []Ban
}

// giftWrapKind is a gift wrap's kind (NIP-59), whose one p tag names the key it's for.
const giftWrapKind nostr.Kind = 1059

// Filters are the filters that select from a relay's store the events the step names, as a seal reads them and a
// delete-events deletes them, one filter each, in this order: its events by ID; each address's every version, by its
// d tag for an addressable kind; every event by its keys; and every gift wrap (NIP-59) tagged to its WrapsTo keys;
// those by and to a key dated at or before its until, when it gives one. A step that names none of them, as one of
// blobs alone, has none. It returns nostr.ParseAddress's refusal of an address that isn't one, which a step ParseStep
// read never holds.
func (s Step) Filters() ([]nostr.Filter, error) {
	var filters []nostr.Filter
	if len(s.Events) > 0 {
		filters = append(filters, nostr.Filter{IDs: slices.Clone(s.Events)})
	}
	for _, text := range s.Addresses {
		address, err := nostr.ParseAddress(text)
		if err != nil {
			return nil, err
		}
		filter := nostr.Filter{Kinds: []nostr.Kind{address.Kind}, Authors: []string{address.PubKey}}
		if address.Kind.Class() == nostr.Addressable {
			filter.Tags = map[string][]string{"d": {address.Identifier}}
		}
		filters = append(filters, filter)
	}
	var until *int64
	if !s.Until.IsZero() {
		seconds := s.Until.Unix()
		until = &seconds
	}
	if len(s.Keys) > 0 {
		filters = append(filters, nostr.Filter{Authors: slices.Clone(s.Keys), Until: until})
	}
	if len(s.WrapsTo) > 0 {
		filters = append(filters, nostr.Filter{Kinds: []nostr.Kind{giftWrapKind},
			Tags: map[string][]string{"p": slices.Clone(s.WrapsTo)}, Until: until})
	}
	return filters, nil
}

// module is the module the step needs, or "" for a step the relay or the moderation worker runs.
func (s Step) module() Module {
	switch s.Kind {
	case KindHold, KindRelease:
		return ModulePolicy
	case KindForget:
		return s.Module
	case KindDeleteBlobs:
		return ModuleBlob
	case KindPurgeCache:
		return ModuleCache
	case KindEvict:
		return ModuleSearch
	}
	return ""
}

// clone is the step with lists of its own.
func (s Step) clone() Step {
	s.Events, s.Addresses, s.Keys = slices.Clone(s.Events), slices.Clone(s.Addresses), slices.Clone(s.Keys)
	s.WrapsTo, s.Blobs, s.URLs = slices.Clone(s.WrapsTo), slices.Clone(s.Blobs), slices.Clone(s.URLs)
	s.Bans = slices.Clone(s.Bans)
	return s
}

// ParseStep reads raw, one JSON object, as a step, strictly: its kind, and only the fields its kind takes (see
// Step), each of its type and shape. A field it doesn't take is NotTaken; one it must give, left out or null, or a
// list given with nothing in it, is NoValue; a step that names nothing it acts on is NoTarget, at "$". A refusal is a
// strict.Errors: strict's own, for a document it refuses, or else this package's problems, each at its path, within
// the bounds a strict.Collector keeps.
func ParseStep(raw []byte) (Step, error) {
	var wire wireStep
	if err := strict.Decode(raw, &wire); err != nil {
		return Step{}, err
	}
	var refusals strict.Collector
	wire.check(&refusals, "$")
	if err := refusals.Err(); err != nil {
		return Step{}, err
	}
	return wire.value(), nil
}

// MarshalJSON writes the step as ParseStep reads it, its times to the second. It refuses, with ParseStep's
// strict.Errors, a step ParseStep would refuse, so nothing writes a step that can't be read back.
func (s Step) MarshalJSON() ([]byte, error) {
	wire := wireStepOf(s)
	var refusals strict.Collector
	wire.check(&refusals, "$")
	if err := refusals.Err(); err != nil {
		return nil, err
	}
	return json.Marshal(wire)
}

// UnmarshalJSON reads raw as ParseStep does, so no decoder takes a step ParseStep refuses: strict gives each of its
// refusals at its path under the step's, as in $.steps[2].bans[0].value.
func (s *Step) UnmarshalJSON(raw []byte) error {
	parsed, err := ParseStep(raw)
	if err != nil {
		return err
	}
	*s = parsed
	return nil
}

// fields is a set of a step's fields.
type fields uint16

// A step's fields, each one bit, in the order a step writes them.
const (
	ticketField fields = 1 << iota
	moduleField
	labelField
	namespaceField
	outcomeField
	toField
	eventsField
	addressesField
	keysField
	wrapsToField
	blobsField
	urlsField
	untilField
	bansField
)

// shape is what a kind of step takes: every field it may give, those it must give, and those it acts on, of which it
// gives one or more.
type shape struct {
	takes, needs, targets fields
}

// shapeOf is the kind's shape, and false for a kind that isn't one.
func shapeOf(k Kind) (shape, bool) {
	switch k {
	case KindSeal:
		targets := eventsField | addressesField | keysField | wrapsToField | blobsField
		return shape{takes: ticketField | targets, needs: ticketField, targets: targets}, true
	case KindDeny, KindUndeny:
		return shape{takes: bansField, needs: bansField}, true
	case KindHold, KindRelease, KindImport:
		return shape{takes: eventsField, needs: eventsField}, true
	case KindDeleteEvents:
		targets := eventsField | addressesField | keysField | wrapsToField
		return shape{takes: targets | untilField, targets: targets}, true
	case KindDeleteBlobs:
		return shape{takes: blobsField | keysField | untilField, targets: blobsField | keysField}, true
	case KindPurgeCache:
		return shape{takes: urlsField, needs: urlsField}, true
	case KindEvict:
		targets := eventsField | addressesField | keysField | blobsField
		return shape{takes: targets, targets: targets}, true
	case KindForget:
		return shape{takes: moduleField | keysField, needs: moduleField | keysField}, true
	case KindLabel, KindUnlabel:
		targets := eventsField | addressesField | keysField
		return shape{takes: labelField | namespaceField | targets, needs: labelField | namespaceField,
			targets: targets}, true
	case KindNotifyAuthor:
		return shape{takes: outcomeField | keysField, needs: outcomeField | keysField}, true
	case KindNotifyReporter:
		return shape{takes: outcomeField, needs: outcomeField}, true
	case KindMove:
		return shape{takes: toField, needs: toField}, true
	}
	return shape{}, false
}

// wireStep is a step as its JSON holds it: a key left out, or given as null, stays nil, and times are seconds.
type wireStep struct {
	Kind      *Kind        `json:"kind,omitempty"`
	Ticket    *string      `json:"ticket,omitempty"`
	Module    *Module      `json:"module,omitempty"`
	Label     *Label       `json:"label,omitempty"`
	Namespace *string      `json:"namespace,omitempty"`
	Outcome   *Outcome     `json:"outcome,omitempty"`
	To        *cases.State `json:"to,omitempty"`
	Events    *[]string    `json:"events,omitempty"`
	Addresses *[]string    `json:"addresses,omitempty"`
	Keys      *[]string    `json:"keys,omitempty"`
	WrapsTo   *[]string    `json:"wrapsTo,omitempty"`
	Blobs     *[]string    `json:"blobs,omitempty"`
	URLs      *[]string    `json:"urls,omitempty"`
	Until     *int64       `json:"until,omitempty"`
	Bans      *[]wireBan   `json:"bans,omitempty"`
}

// wireBan is a ban as its JSON holds it.
type wireBan struct {
	Type  *bans.Subject `json:"type,omitempty"`
	Value *string       `json:"value,omitempty"`
	At    *int64        `json:"at,omitempty"`
}

// wireField is one of a step's fields as check reads it: its key, its bit, whether the step gives it, and the check
// of its value.
type wireField struct {
	key     string
	bit     fields
	isGiven bool
	check   func(refusals *strict.Collector, path string)
}

// wireStepOf is the step as its JSON holds it: an empty value is a key left out, and a nil list too.
func wireStepOf(s Step) wireStep {
	wire := wireStep{Kind: present(s.Kind), Ticket: present(s.Ticket), Module: present(s.Module),
		Label: present(s.Label), Namespace: present(s.Namespace), Outcome: present(s.Outcome), To: present(s.To),
		Events: listOf(s.Events), Addresses: listOf(s.Addresses), Keys: listOf(s.Keys), WrapsTo: listOf(s.WrapsTo),
		Blobs: listOf(s.Blobs), URLs: listOf(s.URLs), Until: seconds(s.Until)}
	if s.Bans != nil {
		written := make([]wireBan, len(s.Bans))
		for index, ban := range s.Bans {
			written[index] = wireBan{Type: present(ban.Type), Value: present(ban.Value), At: seconds(ban.At)}
		}
		wire.Bans = &written
	}
	return wire
}

// fieldList is the step's fields, in the order a step writes them.
func (w wireStep) fieldList() []wireField {
	return []wireField{
		{"ticket", ticketField, w.Ticket != nil, func(r *strict.Collector, path string) {
			if !isTicketNumber(*w.Ticket) {
				r.Refuse(path, cases.NotATicketNumber)
			}
		}},
		{"module", moduleField, w.Module != nil, func(r *strict.Collector, path string) {
			if *w.Module != ModulePolicy && *w.Module != ModulePush {
				r.Refuse(path, BadModule)
			}
		}},
		{"label", labelField, w.Label != nil, func(r *strict.Collector, path string) {
			if !w.Label.isKnown() {
				r.Refuse(path, BadLabel)
			}
		}},
		{"namespace", namespaceField, w.Namespace != nil, func(r *strict.Collector, path string) {
			if !isPlainName(*w.Namespace) {
				r.Refuse(path, BadNamespace)
			}
		}},
		{"outcome", outcomeField, w.Outcome != nil, func(r *strict.Collector, path string) {
			if !w.Outcome.isKnown() {
				r.Refuse(path, BadOutcome)
			}
		}},
		{"to", toField, w.To != nil, func(r *strict.Collector, path string) {
			if *w.To != cases.Held && *w.To != cases.Decided {
				r.Refuse(path, BadMove)
			}
		}},
		{"events", eventsField, w.Events != nil, eachOf(w.Events, isHex64, NotHex)},
		{"addresses", addressesField, w.Addresses != nil, eachOf(w.Addresses, isAddress, BadAddress)},
		{"keys", keysField, w.Keys != nil, eachOf(w.Keys, isHex64, NotHex)},
		{"wrapsTo", wrapsToField, w.WrapsTo != nil, eachOf(w.WrapsTo, isHex64, NotHex)},
		{"blobs", blobsField, w.Blobs != nil, eachOf(w.Blobs, isHex64, NotHex)},
		{"urls", urlsField, w.URLs != nil, eachOf(w.URLs, isLink, BadURL)},
		{"until", untilField, w.Until != nil, func(r *strict.Collector, path string) {
			byKey := w.Keys != nil || w.WrapsTo != nil
			switch {
			case !isTime(*w.Until):
				r.Refuse(path, BadTime)
			case !byKey || w.Events != nil || w.Addresses != nil || w.Blobs != nil:
				r.Refuse(path, UntilWithoutKeys)
			}
		}},
		{"bans", bansField, w.Bans != nil, func(r *strict.Collector, path string) {
			if len(*w.Bans) == 0 {
				r.Refuse(path, NoValue)
			}
			for index, ban := range *w.Bans {
				if r.IsFull() {
					return
				}
				ban.check(r, path+"["+strconv.Itoa(index)+"]", *w.Kind == KindUndeny)
			}
		}},
	}
}

// check refuses what the step breaks, at each value's path under base, the step's own, in the order of a step's
// keys: its kind first, then each field its kind doesn't take, must give or gives wrongly, and last, at base, a step
// that names nothing to act on.
func (w wireStep) check(refusals *strict.Collector, base string) {
	if w.Kind == nil {
		refusals.Refuse(base+".kind", NoValue)
		return
	}
	shape, isKind := shapeOf(*w.Kind)
	if !isKind {
		refusals.Refuse(base+".kind", BadKind)
		return
	}
	for _, field := range w.fieldList() {
		if refusals.IsFull() {
			return
		}
		path := base + "." + field.key
		switch {
		case field.isGiven && shape.takes&field.bit == 0:
			refusals.Refuse(path, NotTaken)
		case field.isGiven:
			field.check(refusals, path)
		case shape.needs&field.bit != 0:
			refusals.Refuse(path, NoValue)
		}
	}
	if shape.namesNothing(w.given()) {
		refusals.Refuse(base, NoTarget)
	}
}

// given is the fields the step gives, whether its kind takes them or not.
func (w wireStep) given() fields {
	var given fields
	for _, field := range w.fieldList() {
		if field.isGiven {
			given |= field.bit
		}
	}
	return given
}

// namesNothing reports whether a step of the shape that gives the fields given names nothing it acts on, which
// ParseStep refuses (NoTarget).
func (s shape) namesNothing(given fields) bool {
	return s.targets != 0 && given&s.targets == 0
}

// namesNothing reports whether the step names nothing its kind acts on, as its shape says.
func (s Step) namesNothing() bool {
	shape, _ := shapeOf(s.Kind)
	return shape.namesNothing(wireStepOf(s).given())
}

// check refuses a ban with no type or value, of a type the ban list doesn't have, or whose value its type doesn't
// take; and its time, which a deny step's vanished ban must give and every other ban leaves out. lifts says the ban
// is an undeny step's, which the ban list dates when it's written.
func (b wireBan) check(refusals *strict.Collector, path string, lifts bool) {
	value := valueOf(b.Value)
	isType, isValue := false, false
	if b.Type == nil {
		refusals.Refuse(path+".type", NoValue)
	} else {
		problem := banProblem(*b.Type, value)
		isType, isValue = problem != BadBanType, problem == ""
		if !isType {
			refusals.Refuse(path+".type", BadBanType)
		}
	}
	switch {
	case b.Value == nil:
		refusals.Refuse(path+".value", NoValue)
	case isType && !isValue:
		refusals.Refuse(path+".value", BadBanValue)
	}
	needsAt := !lifts && isType && *b.Type == bans.Vanished
	switch {
	case b.At != nil && (lifts || isType && !needsAt):
		refusals.Refuse(path+".at", NotTaken)
	case b.At == nil && needsAt:
		refusals.Refuse(path+".at", NoValue)
	case b.At != nil && !isTime(*b.At):
		refusals.Refuse(path+".at", BadTime)
	}
}

// value is the step a checked wireStep holds, its times in UTC.
func (w wireStep) value() Step {
	step := Step{Kind: *w.Kind, Ticket: valueOf(w.Ticket), Module: valueOf(w.Module), Label: valueOf(w.Label),
		Namespace: valueOf(w.Namespace), Outcome: valueOf(w.Outcome), To: valueOf(w.To), Events: listValue(w.Events),
		Addresses: listValue(w.Addresses), Keys: listValue(w.Keys), WrapsTo: listValue(w.WrapsTo),
		Blobs: listValue(w.Blobs), URLs: listValue(w.URLs), Until: timeOf(w.Until)}
	if w.Bans != nil {
		step.Bans = make([]Ban, len(*w.Bans))
		for index, ban := range *w.Bans {
			step.Bans[index] = Ban{Type: *ban.Type, Value: *ban.Value, At: timeOf(ban.At)}
		}
	}
	return step
}

// banProblem is how the ban list refuses a ban of subject's value: BadBanType for a subject it doesn't have,
// BadBanValue for a value the subject doesn't take, or "" for none. It asks the ban list itself (package bans), so a
// plan bans only what the ban list can write.
func banProblem(subject bans.Subject, value string) strict.Problem {
	entry := bans.Entry{Subject: subject, Value: value, Why: "plans", Ticket: "plans", At: time.Unix(1, 0)}
	_, err := bans.Parse(nil).Append(entry)
	switch {
	case err == nil:
		return ""
	case errors.Is(err, bans.ErrSubject):
		return BadBanType
	}
	return BadBanValue
}

// eachOf checks a list: NoValue for one given with nothing in it, and problem at each value isValid refuses.
func eachOf(values *[]string, isValid func(string) bool, problem strict.Problem) func(*strict.Collector, string) {
	return func(refusals *strict.Collector, path string) {
		if len(*values) == 0 {
			refusals.Refuse(path, NoValue)
		}
		for index, value := range *values {
			if refusals.IsFull() {
				return
			}
			if !isValid(value) {
				refusals.Refuse(path+"["+strconv.Itoa(index)+"]", problem)
			}
		}
	}
}

// isKnown reports whether the label is one of the three.
func (l Label) isKnown() bool {
	return l == LabelRemoved || l == LabelHeld || l == LabelWarning
}

// isKnown reports whether the outcome is one of the three.
func (o Outcome) isKnown() bool {
	return o == OutcomeRemoved || o == OutcomeHeld || o == OutcomeApproved
}

// isTicketNumber reports whether text is a ticket number as cases.TicketNumber writes it: R and three groups of four
// symbols, in capitals, so each ticket has one text.
func isTicketNumber(text string) bool {
	number, err := cases.ParseTicketNumber(text)
	return err == nil && number.String() == text
}

// isHex64 reports whether text is 64 lowercase hex digits: an event's ID, a key or a SHA-256.
func isHex64(text string) bool {
	if len(text) != 64 {
		return false
	}
	for _, c := range []byte(text) {
		if (c < '0' || c > '9') && (c < 'a' || c > 'f') {
			return false
		}
	}
	return true
}

// isAddress reports whether text is an address an event has, written as package nostr writes it.
func isAddress(text string) bool {
	address, err := nostr.ParseAddress(text)
	return err == nil && utf8.ValidString(text) && address.String() == text
}

// isLink reports whether text is an absolute http or https URL with a host and no user.
func isLink(text string) bool {
	link, err := url.Parse(text)
	return err == nil && (link.Scheme == "https" || link.Scheme == "http") && link.Host != "" && link.User == nil &&
		link.Opaque == ""
}

// isPlainName reports whether text is 1 to 128 ASCII letters, digits, and - _ . or :, as a label namespace is.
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

// largestTime is 2^53 − 1, the largest number of seconds every JSON reader holds exactly, as Nostr's dates are.
const largestTime = 1<<53 - 1

// isTime reports whether seconds is a time a step holds: from 1 to 2^53 − 1 seconds after 1970 began.
func isTime(seconds int64) bool {
	return seconds >= 1 && seconds <= largestTime
}

// present is a pointer to value, or nil for an empty one.
func present[T ~string](value T) *T {
	if value == "" {
		return nil
	}
	return &value
}

// valueOf is what value points to, or the empty value for nil.
func valueOf[T ~string](value *T) T {
	if value == nil {
		return ""
	}
	return *value
}

// listOf is a pointer to a copy of values, or nil for a nil list.
func listOf(values []string) *[]string {
	if values == nil {
		return nil
	}
	copied := append([]string{}, values...)
	return &copied
}

// listValue is what values points to, or nil.
func listValue(values *[]string) []string {
	if values == nil {
		return nil
	}
	return *values
}

// seconds is a pointer to t's seconds since 1970, or nil for the zero time.
func seconds(t time.Time) *int64 {
	if t.IsZero() {
		return nil
	}
	s := t.Unix()
	return &s
}

// timeOf is the time seconds since 1970 gives, in UTC, or the zero time for nil.
func timeOf(seconds *int64) time.Time {
	if seconds == nil {
		return time.Time{}
	}
	return time.Unix(*seconds, 0).UTC()
}
