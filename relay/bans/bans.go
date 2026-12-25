// Package bans is a relay's ban list: the decisions a relay's moderators make about keys, networks, events and
// blobs, kept as one file that every part of the relay reads, so a ban made once holds everywhere. The write policy
// refuses what it bans, the gate neither takes nor serves it, the blob server refuses a banned blob, search drops it,
// and the push relay refuses a banned key's pushes.
//
// Each entry bans one value of one subject: a key; a network; an address, every version of an addressable or
// replaceable event; an event; a blob, by its hash; a key that vanished (NIP-62), whose events dated before it did are
// refused; a device, by a keyed hash; or an event held for review, which isn't served until it's decided. An entry says
// why (a reason id), on which ticket, at what time, and, if it lapses, until when. Nothing is removed: a decision is
// undone by a later entry that lifts it, and the latest entry for a value is the one in force.
//
// The file is JSON lines, one entry a line, that only grow; a program that writes them appends what Append builds, and
// those that read them Parse the file. A line Parse can't read is left out, and Problems says which, by number, never
// by its text. The moderators' tools are the only writers; every other part reads. Now and then a writer compacts the
// file: Snapshot builds the entries in force, and the writer puts them in the file's place. Package banfile keeps the
// list in its file: its reader keeps a list current as the file changes, and its writer appends to it.
//
// # The file
//
// Each line is one JSON object, ended by a newline, with its keys in this order: "v", the format's version, 1;
// "type", the subject; "value"; "lift": true, on a lift alone; "why"; "ticket"; "at" and, when the ban lapses,
// "until", each in seconds since 1970 began; "prev"; and "hash", last:
//
//	{"v":1,"type":"key","value":"<64 hex>","why":"spam.repeat","ticket":"T-1","at":1764547200,"prev":"<64 hex>","hash":"<64 hex>"}
//
// An empty line holds nothing, as in NDJSON, so a file made with echo starts a list; a line of spaces isn't empty.
//
// The two last make a chain. "hash" is the SHA-256, as 64 lowercase hex digits, of every byte of the line before
// `,"hash":"`, and "prev" is the hash of the line before it, so each line's hash covers the line before it too. A new
// list's first line follows 64 zeros; a snapshot's first line follows the last line of the list it compacts, so
// whoever kept that line's hash can tell the snapshot came from it.
//
// So an edit by hand shows up where it is: a changed byte no longer hashes to its line's hash (Edited), and a line
// removed between two others, moved or added no longer follows the line before it (Unlinked). The file alone can't
// show lines removed from its start or its end: its first line may follow any hash, since a snapshot's follows the
// list it compacted, and no line follows its last. Only a program that kept a hash from the copy it last read can
// tell; package banfile's reader keeps none. The hash takes no key, so the chain finds edits, not someone who writes
// the file and makes every hash after an edit again; the file's permissions stop that.
//
// It works on values only: no I/O, no clock and no logging. The time comes in as a value.
//
// Level: atom.
package bans
