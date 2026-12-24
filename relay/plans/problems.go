package plans

import "github.com/noidme-git/NamusKit/relay/strict"

// The problems this package finds in a plan or a step, beside strict's own. Each is a strict.Problem: ParsePlan and
// ParseStep give them in a strict.Errors, at the path of the value that breaks the rule, and so does a refused write.
// Each says what the value must be, never what it was. A ticket that isn't one is cases.NotATicketNumber.
const (
	// NoValue is a value a plan or a step must give that it leaves out or gives as null, or a list given with
	// nothing in it, which a step leaves out when it has none.
	NoValue strict.Problem = "no value"
	// BadKind is a kind that isn't one of a step's, as Kinds lists them.
	BadKind strict.Problem = "not a step kind: one of those Kinds lists, as written in lower case"
	// NotTaken is a field the step's kind doesn't take, or a ban's time on a ban that takes none.
	NotTaken strict.Problem = "a field this kind of step doesn't take"
	// NoTarget is a step that names nothing to act on, of the fields its kind acts on.
	NoTarget strict.Problem = "a step that names nothing to act on"
	// NotHex is an event's ID, a key or a blob's SHA-256 that isn't 64 lowercase hex digits.
	NotHex strict.Problem = "not 64 lowercase hex digits"
	// BadAddress is text that isn't an address an event has, kind:pubkey:d, as an a tag writes it.
	BadAddress strict.Problem = "not an address: kind:pubkey:d of a replaceable or addressable kind"
	// BadURL is a link that isn't an absolute http or https URL with a host and no user.
	BadURL strict.Problem = "not a link: an absolute http or https URL with a host and no user"
	// BadTime is a time that isn't whole seconds since 1970 from 1 to 2^53 − 1.
	BadTime strict.Problem = "not a time: whole seconds since 1970, from 1 to 2^53 − 1"
	// UntilWithoutKeys is an until on a step that doesn't select by key alone: it bounds by date what keys, and the
	// gift wraps to them, select, and nothing else.
	UntilWithoutKeys strict.Problem = "an until on a step that doesn't select by key alone"
	// BadBanType is a ban of a type the ban list doesn't have.
	BadBanType strict.Problem = "not a ban's type: key, network, address, event, hash, vanished, device or held"
	// BadBanValue is a ban's value that its type doesn't take, or doesn't write that way, as the ban list reads it.
	BadBanValue strict.Problem = "a value its type of ban doesn't take, or doesn't write that way"
	// BadLabel is a public label that isn't one of the coarse three: a label never says why.
	BadLabel strict.Problem = "not a public label: removed, held or warning"
	// BadNamespace is a label namespace that isn't 1 to 128 ASCII letters, digits, and - _ . or :.
	BadNamespace strict.Problem = "not a label namespace: 1 to 128 ASCII letters, digits, and - _ . or :"
	// BadModule is a module that keeps nothing a key leaves behind, which a forget step names.
	BadModule strict.Problem = "not a module that keeps what a key leaves: policy or push"
	// BadOutcome is an outcome that isn't one a notice tells.
	BadOutcome strict.Problem = "not an outcome: removed, held or approved"
	// BadMove is a state a plan doesn't leave a case in: a plan ends a case held or decided, never closed, so the
	// decision can still be appealed.
	BadMove strict.Problem = "not where a plan leaves a case: held or decided"
)
