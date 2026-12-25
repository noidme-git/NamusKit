// Package bloblife decides what becomes of a blob a server holds, from its first upload to its deletion: who owns
// it, whether it may be served, what a safety check found and what a moderator must see, and when it goes. It keeps
// no blob and no record itself: each decision takes a blob's Record and returns the new one, with the Effects the
// server carries out, so the server stores the record, writes the drafts and deletes the bytes, and this package
// holds every rule they follow.
//
//   - An upload of a hash the server holds already stores nothing again: its uploader becomes one of the blob's
//     owners, and the server answers with the blob's Descriptor (BUD-02). A hash the relay's ban list bans is
//     refused with Banned, and an upload by a key it bans with BannedKey.
//   - A new blob is pending, and a namespace with a Classifier asks it at once: its verdict makes the blob clean,
//     which is served; flagged, which is quarantined until a moderator Decides it clean or blocked; or blocked, which
//     is quarantined, refused on every upload as a ban is, and kept until a takedown deletes it. A namespace for
//     public images serves no pending blob; one for sealed bytes has no classifier and serves each blob at once. A
//     hash the ban list bans is served to no one.
//   - A flag or a block drafts a ticket (contract.TicketDraft) for the moderators, of the clock class the policy gives
//     the classifier's label, which the server hands to the moderation worker. A flag's draft gives that label as its
//     reason; a block's gives BlockedReasonID, on which the worker, the ban list's one writer, bans the blob's hash,
//     so the relay refuses it everywhere, as contract.SafetyBlocked says. A check that reaches no verdict, as
//     when the classifier's service is down, is no failure: it keeps the blob pending and due again after a wait that
//     grows with each try, and the server, which owns the clock, runs it again then.
//   - A namespace that takes reports (BUD-09) reads each, signed by its reporter, as a ticket draft about every blob
//     it names that the server holds, for the type of report it gives it, naming the report, its reporter, what else
//     it names and the blob's owners, and never what it says. A body that isn't such a report is refused with
//     BadReport, one signed by a key the ban list bans with BannedKey, and one of blobs the server holds none of
//     with NotHeld.
//   - Retention deletes a blob no live event has ever named, OrphanAfter after its last upload, as each upload of it
//     gives its uploader that long to publish an event naming it; one live events have named, but none for
//     UnusedAfter, since one last did or it was last uploaded, so an upload never brings a deletion sooner; and any
//     blob past its Lifetime from its first upload, by its record and the time; never one a ticket holds, or one
//     quarantined for a moderator.
//   - An owner's delete (BUD-12) removes that owner: the blob goes once no owner is left, unless something holds it,
//     and a moderator's Takedown deletes it at once, whoever owns it. A delete by a key the ban list bans is refused
//     with BannedKey, so a banned key removes nothing it uploaded. List gives an owner's blobs.
//   - Each decision after which the server no longer serves a blob it may have served, a deletion or a quarantine,
//     asks it to purge the copies a cache in front of it keeps of the blob's URLs (Record.URLs).
//
// The server makes one decision at a time on each blob: it holds the blob from reading its record to storing what the
// decision returns, so a decision always reads the record the one before it stored. A record read before another
// decision was stored is stale, and a decision on it would undo that one. A safety check is the one decision that
// waits on a service outside the server, so it comes in two steps: Check asks the classifier and holds nothing, and
// Apply, with the blob held, applies what it found to the record read again then, or nothing, if another decision
// has moved the blob on. The server asks one check at a time about a blob, since its record can't show a check in
// flight; a second asked meanwhile costs the classifier a call and moves the blob no further.
//
// It works on values, the ban list and the time it's given, and the classifier it's made with: no I/O and no
// logging. The server logs what it does with the effects, and a check's Err, in counts.
//
// Level: molecule.
package bloblife
