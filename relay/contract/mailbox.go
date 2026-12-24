package contract

import (
	"context"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The problems every Mailbox shares, so a caller tells them from the rest whichever implementation it holds.
const (
	// NotForThisKey is a gift wrap, or a sealed payload, made for another key than the mailbox's: one with no p tag,
	// more than one, or one that names another key. A mailbox opens none of it, and its caller passes it over.
	NotForThisKey strict.Problem = "made for another key"
)

// Mailbox is one key's private mail: it opens the gift wraps (NIP-59) made for its key, wraps messages from its key
// to others, and seals bytes from its key to another (NIP-44), so a relay service reads and writes private messages
// without holding a secret key. The key stays with whatever holds it: a key in memory, a remote signer, or an
// operator's machine.
//
// A relay gives each of its key roles a mailbox of its own: its operator's key, which signs notices, and the key it
// takes reports at, which can be replaced on its own. So a service takes the mailbox of the role it works for, and a
// mailbox that leaks gives up one role, not both.
type Mailbox interface {
	// PublicKey is the mailbox's key, as 64 lowercase hex digits: the key its wraps are made for, and the key what
	// it wraps and seals comes from.
	PublicKey() string
	// Unwrap opens a gift wrap of kind 1059 made for the mailbox's key, as its one p tag says, into the seal its
	// sender signed and the rumor inside. It returns NotForThisKey for a wrap made for another key, which it doesn't
	// open; and another error for a wrap it can't open: one of another kind, or that isn't a gift wrap, or that
	// someone changed, a seal whose signature fails, or a rumor whose author isn't the seal's.
	Unwrap(ctx context.Context, wrap nostr.Event) (Unwrapped, error)
	// Wrap makes the gift wrap that carries rumor to the key to, from the mailbox's key: it sets the rumor's PubKey
	// to the mailbox's key and its ID to the one its fields give (ComputeID), signs neither, seals it, and wraps the
	// seal in a kind 1059 event to to, signed by a key made for that wrap alone, so it names no sender. It returns
	// the wrap, which the caller publishes; rumor doesn't change. It returns nostr.NotLowercaseHex for a to that
	// isn't 64 lowercase hex digits.
	Wrap(ctx context.Context, rumor nostr.Event, to string) (nostr.Event, error)
	// Seal seals data from the mailbox's key to the key to, so only to's holder opens it, knowing the mailbox's key,
	// and returns the payload (NIP-44 version 2, in base64). It returns nostr.NotLowercaseHex for a to that isn't 64
	// lowercase hex digits.
	Seal(ctx context.Context, data []byte, to string) (string, error)
}

// Unwrapped is what a gift wrap holds: the seal its sender signed, which says who sent it, and the rumor inside.
type Unwrapped struct {
	// Seal is the kind 13 event the sender signed around the rumor. Its PubKey is the sender's.
	Seal nostr.Event
	// Rumor is the message itself: an event its author never signed, so it can't be passed on as theirs. Its PubKey
	// is the seal's, and its ID the one its fields give.
	Rumor nostr.Event
}
