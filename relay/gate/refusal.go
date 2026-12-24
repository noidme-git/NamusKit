package gate

import (
	"fmt"
	"maps"
	"slices"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Error is a refusal of the package's: a value it doesn't take.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// Refusal is why the gate refuses what a connection asks: the rule that refused, by the id a client reads in a
// refusal's brackets (package nostr's Reason), so that it words the refusal in its user's language.
type Refusal string

// The gate's refusals of reads.
const (
	// ReadNeedsLogin is a read that only a logged-in connection may make, from one that hasn't logged in.
	ReadNeedsLogin Refusal = "read.login"
	// ReadNeedsRecipient is a read of events their recipients read, by a filter that names no recipient (#p).
	ReadNeedsRecipient Refusal = "read.recipient"
	// ReadNeedsRecipientLogin is a read of events for a recipient (#p) the connection didn't log in as, and who has
	// logged in to the relay.
	ReadNeedsRecipientLogin Refusal = "read.recipient-key"
	// ReadNeedsModerator is a read of events only moderators read, by a connection logged in as none of them.
	ReadNeedsModerator Refusal = "read.moderators"
	// ReadNotServed is a read of events the relay serves to no one.
	ReadNotServed Refusal = "read.none"
)

// The gate's refusals of writes.
const (
	// WriteNeedsLogin is a write that only a logged-in connection may make, from one that hasn't logged in.
	WriteNeedsLogin Refusal = "write.login"
	// WriteNeedsAuthor is a write that only its author may make, from a connection that didn't log in as its author.
	WriteNeedsAuthor Refusal = "write.author"
	// WriteNotTaken is a write of events the relay takes from no one.
	WriteNotTaken Refusal = "write.none"
	// WriteNeedsAttestation is a write its rule takes only with an attestation, from a connection that holds none.
	WriteNeedsAttestation Refusal = "write.attest"
)

// The gate's refusals of logins.
const (
	// LoginBanned is a login as a key the relay bans, or from a device it bans. It says neither which, so a refusal
	// gives no hint of what to change to get around it.
	LoginBanned Refusal = "ban.login"
)

// Words are the words of the gate's refusals, by the refusal they word, as an operator's profile gives them: words a
// person reads, never what a connection sent. A refusal the profile doesn't word has the package's own.
type Words map[Refusal]string

// Reason is the refusal r as a relay sends it: its code, its words, and r as its rule, which a client maps to words
// of its own. A profile that keeps its refusals' text as it was sends them with no rule (Rule set to ""). A refusal
// the package doesn't give is restricted, with no rule.
func (w Words) Reason(r Refusal) nostr.Reason {
	code, words, known := r.wording()
	if !known {
		return nostr.Reason{Code: nostr.CodeRestricted, Words: "refused"}
	}
	if given, found := w[r]; found {
		words = given
	}
	return nostr.Reason{Code: code, Words: words, Rule: string(r)}
}

// wording is the code of r and the package's own words for it; false for a refusal the package doesn't give. A
// refusal that logging in, as some key or with an attestation, can lift is auth-required (NIP-42); any other is
// restricted.
func (r Refusal) wording() (nostr.Code, string, bool) {
	switch r {
	case ReadNeedsLogin:
		return nostr.CodeCredentialRequired, "log in to read from this relay", true
	case ReadNeedsRecipient:
		return nostr.CodeRestricted, "these events are read by their recipient (#p)", true
	case ReadNeedsRecipientLogin:
		return nostr.CodeCredentialRequired, "log in as the key these events are for", true
	case ReadNeedsModerator:
		return nostr.CodeRestricted, "only moderators read these events", true
	case ReadNotServed:
		return nostr.CodeRestricted, "this relay doesn't serve these events", true
	case WriteNeedsLogin:
		return nostr.CodeCredentialRequired, "log in to publish", true
	case WriteNeedsAuthor:
		return nostr.CodeCredentialRequired, "log in as the author to publish", true
	case WriteNotTaken:
		return nostr.CodeRestricted, "this relay doesn't take these events", true
	case WriteNeedsAttestation:
		return nostr.CodeCredentialRequired, "log in with an attestation to publish", true
	case LoginBanned:
		return nostr.CodeRestricted, "this login is refused", true
	}
	return "", "", false
}

// The words a profile may not give.
const (
	// ErrWordsRefusal is words for a refusal the gate doesn't give.
	ErrWordsRefusal Error = "gate: words for a refusal the gate doesn't give"
	// ErrWords is words a refusal can't hold.
	ErrWords Error = "gate: words a refusal can't hold"
)

// Validate returns nil when every refusal w words is one the package gives (ErrWordsRefusal), and its words are one
// line a reason holds, read back as they are whether the reason gives its rule or not (ErrWords). Its error names the
// first such refusal, in the order of their ids, and never quotes the words.
func (w Words) Validate() error {
	for _, r := range slices.Sorted(maps.Keys(w)) {
		code, _, known := r.wording()
		if !known {
			return fmt.Errorf("gate: words for %q: %w", r, ErrWordsRefusal)
		}
		withRule := nostr.Reason{Code: code, Words: w[r], Rule: string(r)}
		withoutRule := nostr.Reason{Code: code, Words: w[r]}
		if withRule.Validate() != nil || withoutRule.Validate() != nil {
			return fmt.Errorf("gate: words for %q: %w", r, ErrWords)
		}
	}
	return nil
}
