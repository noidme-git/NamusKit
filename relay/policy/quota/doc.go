// Package quota holds a relay's write-policy rules about how much each author may keep and change, and which events
// wait for a moderator: each one step of a profile's chain (package chain), made by the constructor Register adds to a
// profile's Registry, from its options as the profile gives them, as "quota" and "hold".
//
//   - Quota caps an author's live items in each category, their new items and the edits of each item in a day, the
//     times one item is renewed, and the new keys one network brings in a day; and keeps each item's first published
//     date. It reads what the relay keeps (package policy's Facts), and records what an accepted event teaches it:
//     the slot its item takes, and its counts.
//   - Hold keeps for review the events of a key the relay first saw a short time ago, a key's events until enough of
//     them were accepted, and those in an area, from new keys or from every key, until the area's hold ends. A held
//     event sent again gets the answer it got first, and one a moderator approved passes as the relay imports it,
//     which its chain (package chain) sees to; one a moderator rejected, which the ban list bans by its ID for
//     that, the hold refuses, so it never waits for review again.
//
// An item is an address (NIP-01): every version of one replaceable or addressable event. Which category's slot a
// version takes, if any, and the date it says its item was first published, a program reads with its own reader of
// the events its profile counts (Reader), such as its listings' reader and catalogue, and passes to the Quota, or to
// Register; so a rule names no app: kinds, caps and areas are its configuration's. A program that names no
// categories gives no reader of them, and a cap that binds only versions that take a slot then doesn't build.
//
// A rule reads the time from the event's Input, and keeps nothing between events but what it worked out for the event
// its chain decides, which it records only once its chain accepts that event. It does no I/O and no logging.
//
// Level: molecule.
package quota
