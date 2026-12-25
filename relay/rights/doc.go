// Package rights answers what a person may ask of a relay's operator about the data the relay holds on their key:
// to vanish, to see an export of it, and to have each request answered within a published period. Each request is a
// data-rights case (package cases, kind Rights), on the clock of Class.
//
//   - Vanish honours a request to vanish (NIP-62). It keeps the key's registration record, sealed to the evidence key
//     the operator keeps off the server, as the request's case's evidence; then runs the vanishing's plan (package
//     plans), which seals all each open case and order about the key holds, what it's about and the key's held
//     events and blobs it holds beyond that, before it deletes the key's events, the gift wraps to it, its blobs,
//     and what the relay's modules keep of it, and refuses its events dated up to the request from then on.
//   - Export answers a request for an export, a GET of ExportPath signed with the key (NIP-98), with a link that
//     works for 7 days, unless Options gives another life. Download serves the export the link names: the cases
//     about the key, with no reporter in them, its labels, its bans and its registration, sealed (NIP-44) from the
//     operator's key to the key, which both then open, and no other key.
//   - Clocks adds to the table the case store opens cases on the clock for data-rights requests: each resolved
//     within 30 days, the operator warned a week before and paged a day before, unless the operator publishes a
//     clock of its own, whose period is 90 days at most.
//   - Erasures checks the erasure orders an outside rights system sends, so a program takes those its Ed25519 key
//     signed for this relay, and nothing else. A relay needs no such system.
//
// For example:
//
//	table, err := rights.Clocks(operatorTable) // the table the case store opens its cases on
//	r, err := rights.New(rights.Options{Instance: instance, Cases: journal, ...})
//	number, err := r.Vanish(ctx, request) // a request to vanish, kind 62, as the relay took it
//	link, err := r.Export(ctx, header, httpauth.Request{Method: "GET", URL: url})
//
// A Rights works through seams the program fills: the case store (Cases), the executor that runs plans (Executor),
// the sealed store (Material), what the relay registered of a key (Registrations), the operator's labels (Labels),
// what the operator's stores hold for a case beyond its subject (Holdings), the ban list, and the operator's mailbox
// (package contract), which seals exports. It names a key's posts and blobs only by reference, never by their
// contents.
//
// It works on values and the seams only: no I/O, no logging; the time comes from Options' clock.
//
// Level: molecule.
package rights
