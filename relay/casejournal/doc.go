// Package casejournal keeps a relay operator's moderation cases (package cases) in a journal that proves its own
// history. Every change to a case is one line of the journal, and each line's hash covers the line before it, so a
// line changed, removed or moved shows where it is; now and then a checkpoint, signed with the operator's audit key,
// vouches for every line before it. The store rebuilds its index of the cases from the journal as it opens, refusing
// a journal that doesn't check, and answers from the index:
//
//	key, err := keyfile.Load(secrets, settings.AuditKey)
//	store, err := casejournal.Open(casejournal.Options{Dir: stateDir, Name: "cases", Now: clock.Now, Table: table,
//		AuditKey: key})
//	file, err := store.OpenCase(c, "system:intake")
//	file, err = store.Apply(file.Number, casejournal.Move(cases.Acknowledged), "staff:7f3a")
//	report, err := store.Verify()
//
// # The journal
//
// The journal is one of package journal's files: a header, then one JSON object a line. A line's keys come in this
// order: "seq", its number in the chain, from 1; "prev", the hash of the line before it; "at", when it was written, in
// seconds since 1970; "actor", who made the change, a member of staff, as "staff:" and their identity, or one of the
// operator's modules, as "system:" and its name; "op", what the change is; "case", the case's ticket number, on a
// line about a case; "data", what the op needs, on an op that needs anything; and "hash", last:
//
//	{"seq":2,"prev":"<64 hex>","at":1764579660,"actor":"staff:7f3a","op":"move","case":"R-7K2M-9QXD-4HTA","data":{"to":"acknowledged"},"hash":"<64 hex>"}
//
// "hash" is the SHA-256, as 64 lowercase hex digits, of the line's canonical form: the line as the store writes it,
// without its "hash" key. The canonical form holds "prev", so each line's hash covers the one before it, and through
// it every line before; a journal's first line follows 64 zeros. A line's canonical form is what it means, not the
// bytes on the disk: the store reads each line strictly, then writes it again to hash it, so spaces, the order of the
// line's own keys and how their values are escaped change nothing, and a changed value changes the hash. Its "data"
// is the exception: it's hashed as it's written, with only the spaces between its parts removed, so the order of the
// keys inside it and how its text is escaped count. A verifier hashes it as it reads it, and a tool that writes the
// file again with its keys sorted changes the hashes.
//
// The ops:
//
//   - "open" opens a case: its data is the case, as cases.Open opened it at the line's time.
//   - "move" moves a case to the state its data names, {"to":"reviewing"}, at the line's time, as cases.Case.Move
//     allows.
//   - "trace" adds traces to a case: its data is {"owners": […], "devices": […], "blobs": […]}, with the kinds it
//     adds, 1 to 64 values of each, each 64 lowercase hex digits.
//   - "shred" records that the case's material in the sealed store has been shredded, and takes no data.
//   - "refer" refers a case to the staff queue its data names, {"queue":"queue.officer"}, or to the general queue,
//     {"queue":""}, where every case opens.
//   - "evidence" adds to a case's evidence the references into the sealed store its data names, {"refs": […]}, 1 to
//     64 of them, those it doesn't hold yet: material sealed for it after it opened. A shredded case holds material
//     again, and is shredded no longer.
//   - "checkpoint", by the actor "system:journal" and about no case, vouches for every line before it.
//   - "snapshot", by "system:journal", holds a case as it stood when the journal was compacted: its data is
//     {"case": …}, with "traces" when it has any, "shredded", the time, once its material is, and "queue" while it's
//     in a staff queue.
//
// "system:journal" is the store's own actor: it writes the checkpoints and the snapshots, and nothing else, and no
// other actor writes them, so a change by it is refused (ErrActor), and a line read with it on any other op, or a
// checkpoint or snapshot by any other actor, is ErrDamaged.
//
// Opening a journal checks every line. A line that doesn't read as one the store writes, or whose op doesn't apply,
// is ErrDamaged; a line whose hash isn't its own is ErrEdited; one that doesn't follow the line before it, by its
// number and its prev, is ErrUnlinked; and a checkpoint the audit key didn't sign is ErrSignature. Each comes as a
// *Break, which names the line by its number in the file, the header line 1, and never its text, so the operator
// finds it without the error repeating it. Verify checks the file the same way while the store runs, as far as the
// store has written it, and also that it still ends there with the last line the store wrote; its Report names the
// last checkpoint that checks. A file that doesn't end with that line is ErrShort, at the line after its last
// checkpoint: lines changed after it, then hashed and chained again, check line by line, so the store vouches only for
// the lines a checkpoint, or its last line, does. Lines another writer adds after the store's last line come to light
// later. Once the store appends a line after them, Verify breaks, and so does the next Open, until a compaction writes
// the file anew from the store's own cases, without them. If the store closes without writing again, the next Open
// checks them as it checks every line (see Checkpoints).
//
// # Checkpoints
//
// A checkpoint's data names the public half of the key that signed it, and the signature, each as lowercase hex:
//
//	{"seq":5,"prev":"<64 hex>","at":1764579840,"actor":"system:journal","op":"checkpoint","data":{"key":"<64 hex>","sig":"<128 hex>"},"hash":"<64 hex>"}
//
// "sig" is the Ed25519 signature, by the audit key, of "casejournal checkpoint v1" and a newline, followed by the
// line's canonical form without its "sig": so it covers the line's number, its time and its prev, and through prev
// every line before it. The audit key is the operator's: an Ed25519 private key as PKCS #8 in PEM, in a key file
// package keyfile reads, which the store won't open without. When it's replaced, the old key's public half goes in
// Options.Retired, so the checkpoints it signed still check; one it signs after the new key's first is ErrSignature.
//
// The store makes a checkpoint after every thousandth line since the last, and after the first line written an hour
// or more after the last checkpoint, or after the journal's first line when it has none; Checkpoint makes one at once,
// for a program that writes rarely to call on a timer, and Close makes one before it closes. A checkpoint vouches for
// what an edit made with every hash after it made again can't: whoever rewrites lines before a checkpoint must sign
// it again, which takes the audit key. It vouches for the lines the store found in its file, too: Open takes the lines
// after the journal's last checkpoint as they check, as a crash before a checkpoint leaves them, and logs how many it
// took, and the next checkpoint signs them with the rest. A program that must tell its own lines from others', as in
// a restored backup, calls Verify right after Open and compares the Report's Last with its Checkpoint. Nor can the
// file alone show lines removed from its end, since no line follows the last: a program that keeps the last
// checkpoint Verify reports, somewhere the journal's writer can't reach, compares the next report with it.
//
// # Compaction
//
// Compact replaces the journal's lines with a snapshot of the cases, so a journal that has grown opens quickly. The
// compacted journal's first line is the old journal's last checkpoint, as it was; then a snapshot line for each case,
// numbered and linked after it; then a checkpoint that signs them. So it checks from its first line, as a journal
// from its start does: a journal may begin with 64 zeros, or with a checkpoint followed by snapshots alone up to the
// next checkpoint. A journal cut short at a checkpoint, with ops where its snapshot should be, is ErrUnlinked, and one
// that ends before its snapshot's checkpoint is ErrShort. The old journal's history isn't kept, only vouched for by
// that first checkpoint: an operator who keeps the history copies the file before compacting, and the copy's last
// checkpoint is the compacted journal's first line.
//
// # Finding cases
//
// Get finds a case by its ticket number, and Query finds the cases in a state, on a clock class, or about one
// offender. A case's Traces say what its subject is known by beyond its own value: the keys that own it, the devices
// it came from (each the keyed hash package bans makes of a device's ID) and the blobs it holds, such as photos, by
// their SHA-256. A case about a key, an address or a blob has the trace its subject gives by itself; the program adds
// the rest with Trace as it learns them, such as an event's author, the device a key posted from, or an event's
// photos. So a key, a device or a photo seen in one case finds every case it's in, for repeat offenders.
//
// Queue gives the cases a Query matches that await a decision, in the order they're due: the soonest due first, by
// the promise of each case's that still runs, its acknowledgement until it's acknowledged and its resolution until
// it's decided; then the cases with none running, such as those on no clock. The queue holds cases alone: an event
// held for review is in it only once the module that holds it opens a case about it and moves the case to held, so
// the queue of held events is the held cases'. A case keeps the due times it opened with, so the queue is the same
// after the journal is replayed or compacted.
//
// Each case is in a staff queue: the general queue, where it opens, until Refer refers it to one the operator names,
// such as one only some of its staff see, as an automatic hold names one for the cases it holds. It stays there,
// whatever its state, until it's referred again. The queue gives each case with the staff queue it's in
// (CaseFile.Queue), and Query.Queues picks the staff queues it gives: none for every one, "" for the general queue
// alone. The store answers every caller alike, so the program that shows the queue decides which staff see which.
//
// # What the journal never holds
//
// A case holds no personal data (package cases): its reporter's contact and its evidence are references into the
// operator's sealed store, plain names that can't carry an address or a message, and an Actor names an identity, and
// a staff queue a part of the queue, the same way. So details, contacts and evidence never enter the journal. What a
// case does hold enters it for good: its ID, its reason and its class are in the line that opens it and in every
// snapshot, and neither Shred nor a compaction takes them out. Package cases takes each as 1 to 128 bytes of any text,
// so the caller passes an ID that names nothing, such as the hex ID of the event a report came in, and a reason and a
// class from the operator's catalogue and table, never text a reporter's device wrote. Shredding a case's data key in
// the sealed store removes its material; Shred then records that it has, and the case keeps no reference from then
// on. The lines written before keep theirs, which name nothing once the key is gone, so every line still checks; and
// a compaction after it leaves no reference to the material in the file.
//
// It logs only what it recovers from, through Options.Log: what package journal recovers from, how many lines Open
// took after the last checkpoint, and a checkpoint that couldn't be written. It never logs a line, a case or a key.
//
// Level: organism.
package casejournal
