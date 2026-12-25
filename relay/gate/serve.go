package gate

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// ServeFilter decides which events the gate passes on to a connection, from a relay's ban list (package bans): an
// EVENT frame the relay sends a client is dropped when the list bans its event, its address or its author, or its
// author vanished (NIP-62) after making it, or it's held for review, which only the read policy's moderators are
// sent. It reads the list in force, so a frame stays dropped while the relay deletes what a moderator banned, and
// after, for a copy of it sent again; a hold drops it until a moderator lifts the hold.
type ServeFilter struct {
	// List is the ban list in force; nil drops nothing.
	List *bans.List
	// Read is the relay's read policy. The connections logged in as one of its Moderators, those it lets read what
	// only moderators read, are sent events held for review; with none, no connection is.
	Read ReadPolicy
}

// Drops reports whether the gate drops an EVENT frame of event, as package nostr's ParseEvent read it, on its way to
// s at now, and the entry it drops it for: the first entry that bans it, in the order package bans' MatchEvent finds
// them, so a ban comes before a hold. A hold drops it unless s logged in as one of Read's moderators. Its cost doesn't
// grow with the list: MatchEvent's map lookups, one for each type of entry that can name the event, and for a held
// event, a look for s's logins among the moderators. The entry's Value names a key, an address or an event: count
// drops by its Subject, and never log its Value.
func (f ServeFilter) Drops(s Session, event nostr.Event, now time.Time) (bans.Entry, bool) {
	if f.List == nil {
		return bans.Entry{}, false
	}
	entry, banned := f.List.MatchEvent(event, now)
	if !banned || entry.Subject == bans.Held && f.Read.moderates(s) {
		return bans.Entry{}, false
	}
	return entry, true
}
