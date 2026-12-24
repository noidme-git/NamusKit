package nostr

import "github.com/noidme-git/NamusKit/relay/strict"

// ParseRumor reads raw, one JSON object, as a rumor: an event its author didn't sign, as a NIP-59 seal carries it.
// It reads it as ParseEvent reads an event, by the same rules, but for two keys: the id may be left out, and a sig,
// which a rumor has none of but some clients write, is read as text and dropped. The event it returns has the ID its
// fields give (ComputeID) and no Sig. A refusal is a strict.Errors, as ParseEvent's are, or WrongID for an id that
// isn't the one its fields give.
func ParseRumor(raw []byte) (Event, error) {
	var wire wireEvent
	if err := strict.Decode(raw, &wire); err != nil {
		return Event{}, err
	}
	var refusals strict.Collector
	if wire.ID != nil && !isLowercaseHex(*wire.ID, 64) {
		refusals.Refuse("$.id", NotLowercaseHex)
	}
	wire.checkHashed(&refusals)
	if err := refusals.Err(); err != nil {
		return Event{}, err
	}
	rumor := wire.hashed()
	rumor.ID = rumor.ComputeID()
	if wire.ID != nil && *wire.ID != rumor.ID {
		return Event{}, WrongID
	}
	return rumor, nil
}

// MarshalRumor writes the event as a rumor, as a NIP-59 seal carries it: one object with the six keys of an event
// but its sig, in NIP-01's order (id, pubkey, created_at, kind, tags, content), written as MarshalJSON writes them.
// It writes the ID as the event gives it, which a rumor's sender sets to ComputeID's; ParseRumor reads it back as the
// event with no Sig.
func (e Event) MarshalRumor() []byte {
	return append(e.appendUnsigned(make([]byte, 0, 192+len(e.Content))), '}')
}
