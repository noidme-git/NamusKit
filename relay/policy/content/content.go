package content

import (
	"slices"

	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/detect"
)

// draftSource names the part of the relay that writes the rule's drafts: its write policy.
const draftSource = "policy"

// The rule's own answers, each after its ID in the answer's rule; no class takes their names (ReservedClass).
const (
	// metadataReason is why it refuses an event whose metadata it can't read whole: "<id>.metadata", at the content.
	metadataReason = "metadata"
	// unscreenedReason is why it holds an event its screen didn't read whole: "hold.<id>.unscreened".
	unscreenedReason = "unscreened"
)

// rule is the content rule, made from its options: what it reads of each kind, the screen it reads with, what it does
// with each class, and where its drafts go.
type rule struct {
	id      string
	screen  *detect.Screen
	reads   map[nostr.Kind]*reading
	on      map[string]*classAction
	open    func(contract.TicketDraft) // where a flag's drafts go; nil when the program takes none
	pending flagged                    // what Check found to flag in the event it decided last
}

// classAction is what the rule does with the classes of one of its actions, as a ClassAction gives it.
type classAction struct {
	action Action
	words  string
	clock  string
	fields map[string]bool // the only fields it reads its classes in; nil for every field
	exempt map[string]bool // the keys whose events it reads as if it weren't there
}

// flagged is what Check found to flag in an event: the event's ID, and each class and field to draft, in the order the
// screen found them.
type flagged struct {
	id    string
	flags []flag
}

// flag is one draft to open: the class found, the field it was found in, and the clock class of its action.
type flag struct {
	class, field, clock string
}

// ID names the rule in its chain.
func (r *rule) ID() string {
	return r.id
}

// Check reads the fields the rule reads of an event of a kind its options list, and gives the verdict of the first
// finding whose action refuses, outright or in silence; else, when its screen didn't read the event whole, a hold as
// unscreened; else the verdict of the first finding whose action holds. Its screen gives it only the findings an entry
// acts on (actsOn), so those it passes over don't count toward the screen's limits. It refuses, in its own words, an
// event whose metadata it reads from content that isn't one whole JSON object. It has no opinion on an event that
// nothing it finds refuses or holds, nor on one of a kind it reads nothing of; what it finds to flag it keeps for
// Commit, unless a moderator approved the event.
func (r *rule) Check(in policy.Input, f policy.Facts) (policy.Verdict, bool) {
	r.pending = flagged{}
	read, isRead := r.reads[in.Event.Kind]
	if !isRead {
		return policy.Verdict{}, false
	}
	fields, isWhole := read.fields(in.Event)
	if !isWhole {
		return r.refusal(policy.Reject, defaultWords, metadataReason, contentField), true
	}
	var screened detect.Screening
	if read.join {
		screened = r.screen.FindJoined(r.actsOn(in.Event.PubKey), fields...)
	} else {
		screened = r.screen.Find(r.actsOn(in.Event.PubKey), fields...)
	}
	held := ""
	var flags []flag
	for _, found := range screened.Findings {
		a := r.on[found.Class] // an entry acts on every finding the screen keeps
		switch a.action {
		case Reject:
			return r.refusal(policy.Reject, a.words, found.Class, found.Field), true
		case Shadow:
			return r.refusal(policy.ShadowReject, a.words, found.Class, found.Field), true
		case Hold:
			if held == "" {
				held = found.Class
			}
		case Flag:
			if each := (flag{class: found.Class, field: found.Field, clock: a.clock}); !slices.Contains(flags, each) {
				flags = append(flags, each)
			}
		}
	}
	switch {
	case !screened.Whole: // what the screen left unread or out may be anything, for a moderator to read
		return policy.HoldFor(r.id + "." + unscreenedReason), true
	case held != "":
		return policy.HoldFor(r.id + "." + held), true
	}
	if len(flags) > 0 && !f.Approved(in.Event.ID) {
		r.pending = flagged{id: in.Event.ID, flags: flags}
	}
	return policy.Verdict{}, false
}

// actsOn keeps the findings an entry of the rule acts on in an event by key: of a class an entry names, in a field the
// entry reads its classes in, unless the entry exempts key.
func (r *rule) actsOn(key string) detect.Keep {
	return func(class, field string) bool {
		a, isNamed := r.on[class]
		return isNamed && (a.fields == nil || a.fields[field]) && !a.exempt[key]
	}
}

// refusal is the verdict that refuses an event as action, in words: invalid, with the rule "<id>.<why>", why being
// the class the screen found or the rule's own reason, and the field.
func (r *rule) refusal(action policy.Action, words, why, field string) policy.Verdict {
	return policy.Verdict{Action: action, Reason: nostr.Reason{Code: nostr.CodeInvalid, Words: words,
		Rule: r.id + "." + why, Field: field}}
}

// Commit opens a draft for each class and field Check found to flag in the event its chain accepted: about the event,
// for the rule "<id>.<class>", at the field, on its action's clock class, from the policy, at the time the relay
// decided, naming the event's author, and its address when it has one. A draft holds none of the event's text.
func (r *rule) Commit(in policy.Input, _ policy.FactsWriter) {
	found := r.pending
	r.pending = flagged{}
	if found.id != in.Event.ID {
		return
	}
	refs := []contract.Ref{{Type: contract.RefKey, Value: in.Event.PubKey}}
	if address, isAddressed := in.Event.Address(); isAddressed {
		refs = append(refs, contract.Ref{Type: contract.RefAddress, Value: address.String()})
	}
	for _, each := range found.flags {
		r.open(contract.TicketDraft{
			Subject:  contract.Ref{Type: contract.RefEvent, Value: in.Event.ID},
			ReasonID: r.id + "." + each.class, Field: each.field, Class: each.clock, Source: draftSource, At: in.Now,
			Refs: slices.Clone(refs),
		})
	}
}
