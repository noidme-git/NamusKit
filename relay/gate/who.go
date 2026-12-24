package gate

// Who is who may read or write a class of events, as a rule names it.
type Who string

// The connections a rule lets read or write. Recipient and AnyModerator are for reads and Author for writes: a rule
// of the other kind refuses them, as NoOne does.
const (
	// Anyone is every connection, logged in or not.
	Anyone Who = "anyone"
	// AnyLogin is a connection logged in as any key.
	AnyLogin Who = "login"
	// Recipient is a logged-in connection whose filter names the events' recipients (#p), each a key it logged in as
	// or one that has never logged in to the relay: a group's tag or a mailbox, which has no private key to log in
	// with.
	Recipient Who = "recipient"
	// AnyModerator is a connection logged in as one of the read policy's moderators.
	AnyModerator Who = "moderators"
	// Author is a connection logged in as the author of the event it writes: its pubkey.
	Author Who = "author"
	// NoOne is no connection.
	NoOne Who = "none"
)
