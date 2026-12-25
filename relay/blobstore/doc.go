// Package blobstore keeps a blob server's blobs: their bytes, their records, and the sweeps that delete those its
// rules no longer keep. The rules are package bloblife's; this package keeps what they decide.
//
//   - A Store holds each blob's bytes under its hash, written whole or not at all. Disk is the store on a mounted
//     volume: sharded folders, each upload a file that's synced and then renamed into place. Another kind, such as
//     object storage, is an adapter of its own, and blobstoretest.Contract checks each against the same rules.
//   - An Index keeps each blob's record (bloblife.Record) in a journal (package journal), so the records outlast a
//     restart and a crash, and runs each decision on a blob while it holds it, keeping what the decision returns:
//     the record, or the blob's bytes removed and then its record; and a purge owed for the blob, when the decision
//     asks for one, until the server has purged it.
//   - A Sweeper, on the clock, reads the relay's stored events, through the relay's scan of its database by default,
//     so no second crowded with events hides one, marks the blobs they name as named now, deletes those retention no
//     longer keeps, and purges what's owed, trying again until each purge succeeds.
//
// A hash is the only name a store takes: the SHA-256 of a blob's bytes, as 64 lowercase hex digits, checked before
// any file is touched, so no request leads it to a path of the request's choosing.
//
// Level: organism.
package blobstore
