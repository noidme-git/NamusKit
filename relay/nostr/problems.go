package nostr

import "github.com/noidme-git/NamusKit/relay/strict"

// The problems this package finds, beside strict's own. Each is a strict.Problem: ParseEvent and ParseFilter give
// them in a strict.Errors, at the path of the value that breaks the rule, and the other functions return them as they
// are, so errors.Is finds them.
const (
	// NoValue is a key an event must give that it leaves out, or gives as null.
	NoValue strict.Problem = "no value"
	// NotLowercaseHex is text that isn't lowercase hex of its field's length: 64 digits for an ID or a public key,
	// and 128 for a signature.
	NotLowercaseHex strict.Problem = "not lowercase hex of its length"
	// OutOfRange is an integer outside its field's range: a kind outside 0 to 65,535, or a date, a since, an until
	// or a limit below 0 or above 2^53 − 1, the largest integer every JSON reader holds exactly.
	OutOfRange strict.Problem = "number out of range"
	// UnnamedTag is a tag with no name: an empty array, or null.
	UnnamedTag strict.Problem = "tag with no name"
	// WrongID is an event whose ID isn't the hash of its fields (ComputeID).
	WrongID strict.Problem = "id isn't the event's hash"
	// BadSignature is an event whose signature isn't its public key's BIP-340 signature of its ID.
	BadSignature strict.Problem = "signature doesn't verify"
	// NotAnAddress is text that isn't an address, kind:pubkey:d.
	NotAnAddress strict.Problem = "not an address"
	// NotAddressable is an address no event has: one of a regular or ephemeral kind, or of a replaceable kind with a
	// d, which a replaceable kind's address leaves empty.
	NotAddressable strict.Problem = "no event has that address"
	// NotAReason is text that isn't a reason as Reason writes one, or a Reason whose text ParseReason doesn't read
	// back as it.
	NotAReason strict.Problem = "not a reason"
	// BadExpiration is an event that gives more than one expiration date (NIP-40), or one that isn't a date.
	BadExpiration strict.Problem = "not one expiration date"
	// NotAMessage is an array that isn't a message NIP-01 gives: one with no label, or with another count of values
	// than its label's.
	NotAMessage strict.Problem = "not a message"
	// NotASubscription is a subscription's ID that's empty or over 64 bytes (NIP-01).
	NotASubscription strict.Problem = "not a subscription ID"
	// NoFilter is a request with no filter, which asks a relay for nothing it can answer.
	NoFilter strict.Problem = "a request with no filter"
)
