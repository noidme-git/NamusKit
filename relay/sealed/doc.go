// Package sealed is an evidence store: it keeps what a relay's moderators need for a while and mustn't keep for
// longer, such as a reporter's contact, the proofs a report brings, and removed content with its registration data.
// Each object is sealed as it's put, kept until its kind's retention ends, and shredded by the first sweep after that:
//
//	store, err := sealed.Open(sealed.Options{Dir: dir, Kinds: schedule, MasterKey: master, Now: clock})
//	ref, err := store.Put("proof", data)
//	data, err := store.Get(ref, "staff:7f3a", "case:K7Q2M9XW3A")
//	shredded, err := store.Sweep()
//
// # Kinds and their retention
//
// The instance gives the store its schedule: each kind of material it keeps, by a name of its own, with the kind's
// class and its retention. There is no default retention: Open refuses a schedule without one, so a service that
// keeps evidence doesn't start until its instance sets how long, and Put refuses a kind the schedule doesn't name.
// An object is kept for its kind's retention from the moment it's put, or longer while a legal hold on it lasts
// (Hold), and Sweep shreds every object whose date has come.
//
// # Two classes of key
//
// An object of an Online kind is case material, which the store opens for staff with Get. Each such object is sealed
// with AES-256-GCM under a data key of its own, and the master key, AES-256-GCM too, wraps the data key. Sweep shreds
// the object by deleting its data key, so a copy of its sealed bytes left anywhere opens no more, and the material of
// one case goes without touching another's.
//
// An object of an Offline kind is kept for the law, such as removed content and its registration data. It's sealed
// with HPKE (RFC 9180: DHKEM(X25519, HKDF-SHA256), HKDF-SHA256, AES-256-GCM) to the evidence key, whose private half
// the operator keeps off the server: the store holds only the public half, so it can't open what it keeps. Record
// gives such an object out, sealed, and OpenRecord opens it where the private half is, for an order. Sweep deletes
// it at its date; a copy taken out before then stays open to that key's holder.
//
// Every key comes from its own key file, through package keyfile: the master key, the evidence key's private half,
// and its public half too, which is no secret but mustn't be swapped. Each file holds 32 bytes as 64 hex digits and a
// newline, and one that doesn't is refused (ErrKey). No refusal of the store's quotes a key, and none of its values
// prints one.
//
// # Reading
//
// Get and Record take who reads, an Actor that names an identity or a module, and why, a reason that names the case
// or the order the read is for, and refuse a read without either. The index records both, for every read, before the
// object is read, and Trail gives an object's entries: its put, its holds, its reads and its shredding. The first
// time the store opens with a master key, the index records the key's check, and Open refuses any other master key
// from then on, so a wrong key opens nothing and wraps nothing.
//
// # The folder
//
// The store keeps its files in a folder the program owns, which Open doesn't make, each readable and writable by its
// owner alone: "index", a journal (package journal) of what was put, held, read and shredded; "objects", a file for
// each object's sealed bytes, named by its reference; and "keys", a file for each Online object's wrapped data key,
// named the same way. A copy of "objects" taken without "keys" stays shreddable. Each file is written beside its
// name, synced and renamed into place, so a crash leaves it whole or not there at all, and Open removes every file
// the index doesn't name. The index is the one record of how long each object is kept and which are held: a folder
// whose index is gone while "objects" or "keys" holds files, Open refuses (ErrDamaged) and changes nothing in, so the
// objects stay until the index is back. Copy and restore the index with "objects" and "keys", never apart: an older
// index names fewer objects and holds. Open refuses the folder, "objects" or "keys" when its group or others may
// write in it (ErrFolder), so no one else can delete a data key, which shreds an object before its date or its hold,
// or rewrite the index. One program opens a store at a time; several goroutines may use it at once.
//
// # The index
//
// The index holds, for each object, its reference, kind, class and dates and the SHA-256 of its sealed bytes, and for
// each hold and read who made it and why: never an object's contents or a key. It keeps them for good, a shredded
// object's too. It only grows, and its lines make a chain:
// each holds the hash of the line before it, and its own hash covers all it holds, so a line edited, removed from
// between two others, or moved stops Open (ErrDamaged), and an object's file that isn't the one put is never given out
// (ErrAuthentication). The chain can't show lines removed from the index's end, and its hashes take no key: it finds
// edits, not someone who rewrites every line after one, which the folder's permissions stop.
//
// Level: organism.
package sealed
