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
// by its text. The moderators' tools are the only writers; every other part reads.
//
// It works on values only: no I/O, no clock and no logging. The time comes in as a value.
//
// Level: atom.
package bans
