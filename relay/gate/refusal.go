package gate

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
