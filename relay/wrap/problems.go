package wrap

import "github.com/noidme-git/NamusKit/relay/strict"

// The problems a Mailbox finds, beside contract.NotForThisKey, nostr's WrongID and BadSignature for a layer someone
// changed, and seal's for a payload that doesn't open.
const (
	// NotAGiftWrap is an event of another kind than a gift wrap's, 1059.
	NotAGiftWrap strict.Problem = "not a gift wrap"
	// TooLarge is a gift wrap larger than the mailbox opens (Options.MaxOpened), which it refuses before it hashes or
	// decrypts any of it.
	TooLarge strict.Problem = "gift wrap too large"
	// NotASeal is a gift wrap that holds no seal: text that isn't an event, or an event of another kind than 13, or
	// one with tags, which NIP-59 gives a seal none of.
	NotASeal strict.Problem = "not a seal"
	// NotARumor is a seal that holds no rumor: text nostr.ParseRumor refuses.
	NotARumor strict.Problem = "not a rumor"
	// NotTheSender is a rumor whose author isn't the key that signed its seal: whoever seals a rumor can't make it
	// another key's.
	NotTheSender strict.Problem = "rumor's author isn't its seal's signer"
)
