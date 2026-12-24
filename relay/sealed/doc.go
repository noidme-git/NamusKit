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
// class and its retention. There is no default retention: Put refuses a kind the schedule doesn't name. An object is
// kept for its kind's retention from the moment it's put, and Sweep shreds every object whose date has come.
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
// # Reading
//
// Get and Record take who reads and why. The index keeps both, for every read, before the object is read.
//
// # The folder
//
// The store keeps its files in a folder the program owns, which Open doesn't make: its index, a journal (package
// journal) of what was put, read and shredded, and a file for each object's sealed bytes and one for each data key,
// each readable and writable by its owner alone. The index holds an object's reference, kind, class and dates, and
// never its contents or a key. Each file is written beside its name, synced and renamed into place, so a crash
// leaves it whole or not there at all. One program opens a store at a time; several goroutines may use it at once.
//
// Level: organism.
package sealed
