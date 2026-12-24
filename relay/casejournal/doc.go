// Package casejournal keeps a relay operator's moderation cases (package cases) in a journal that proves its own
// history. Every change to a case is one line of the journal, and each line's hash covers the line before it, so a
// line changed, removed or moved shows where it is. The store rebuilds its index of the cases from the journal as it
// opens, refusing a journal that doesn't check, and answers from the index:
//
//	store, err := casejournal.Open(casejournal.Options{Dir: stateDir, Name: "cases", Now: clock.Now, Table: table})
//	file, err := store.OpenCase(c, "system:intake")
//	file, err = store.Apply(file.Number, casejournal.Move(cases.Acknowledged), "staff:7f3a")
//	report, err := store.Verify()
//
// # The journal
//
// The journal is one of package journal's files: a header, then one JSON object a line. A line's keys come in this
// order: "seq", its number in the chain, from 1; "prev", the hash of the line before it; "at", when it was written, in
// seconds since 1970; "actor", who made the change, a member of staff or a module of the operator's; "op", what the
// change is; "case", the case's ticket number, on a line about a case; "data", what the op needs, on an op that needs
// anything; and "hash", last:
//
//	{"seq":2,"prev":"<64 hex>","at":1764579660,"actor":"staff:7f3a","op":"move","case":"R-7K2M-9QXD-4HTA","data":{"to":"acknowledged"},"hash":"<64 hex>"}
//
// "hash" is the SHA-256, as 64 lowercase hex digits, of the line's canonical form: the line as the store writes it,
// without its "hash" key. The canonical form holds "prev", so each line's hash covers the one before it, and through
// it every line before; a journal's first line follows 64 zeros. A line's canonical form is what it means, not the
// bytes on the disk: the store reads each line strictly, then writes it again to hash it, so spaces or the order of
// its keys change nothing, and a changed value changes the hash.
//
// The ops:
//
//   - "open" opens a case: its data is the case, as cases.Open opened it at the line's time.
//   - "move" moves a case to the state its data names, {"to":"reviewing"}, at the line's time, as cases.Case.Move
//     allows.
//
// Opening a journal checks every line. A line that doesn't read as one the store writes, or whose op doesn't apply,
// is ErrDamaged; a line whose hash isn't its own is ErrEdited; and one that doesn't follow the line before it, by its
// number and its prev, is ErrUnlinked. Each comes as a *Break, which names the line by its number in the file, the
// header line 1, and never its text, so the operator finds it without the error repeating it. Verify checks the file
// the same way while the store runs, and also that it still ends with the last line the store wrote.
//
// The chain finds an edit, not someone who writes the file and makes every hash after an edit again: the file's
// permissions stop that. Nor can the file alone show lines removed from its end, since no line follows the last; the
// Report Verify gives names the last line that checks, for a program that keeps it to compare.
//
// It logs nothing but what package journal recovers from, through Options.Log, and never a line.
//
// Level: organism.
package casejournal
