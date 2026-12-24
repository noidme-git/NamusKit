package nostr

// LoginKind is NIP-42's kind for a login event: the event a client signs to log in to a relay, over the challenge the
// relay sent it.
const LoginKind Kind = 22242

// LoginEvent is the login event (NIP-42) a client signs to log in to the relay at relayURL, over the challenge the
// relay sent in an AUTH, dated createdAt: kind 22242, with a relay tag and a challenge tag, and no content. A Signer
// signs it, and LoginMessage carries it.
func LoginEvent(relayURL, challenge string, createdAt int64) Event {
	return Event{Kind: LoginKind, CreatedAt: createdAt, Tags: [][]string{{"relay", relayURL}, {"challenge", challenge}}}
}
