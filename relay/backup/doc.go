// Package backup backs up a relay and restores it: the events it keeps for good, and the files that hold its state,
// sealed to a backup key whose private half its operator keeps off the server.
//
//	key, err := keyfile.Load(scope, settings.Key) // the public half
//	made, err := backup.Make(ctx, backup.Options{Events: store, Kinds: settings.Kinds, Files: settings.Files,
//		Key: key, Target: backup.Folder{Path: "/var/backups/relay"}, Work: workFolder, Now: clock.Now, Log: log})
//
//	err = backup.Open(privateHalf, made.Name, sealed, archive) // where the private half is kept
//
//	restored, err := backup.Restore(ctx, backup.RestoreOptions{Archive: archive, Events: store,
//		Files: settings.Files, Bans: banListPath, Now: clock.Now, Log: log})
//
// # What a backup holds
//
// Make asks the event store, strfry, for the kinds of event it's given and deletions (kind 5), always: a restore
// without the deletions would bring back what their authors deleted. It keeps an event of another kind the store gives
// out of the backup, so a backup holds only what it was asked for, and it refuses to be asked for gift wraps (kind
// 1059), whose p tags name who each was for, so a backup never holds one. Then it copies each state file
// it's given: the ban list, the hold store, the case journal, the blob index. It copies them after the export, so the
// ban list a backup holds is at least as new as its events.
//
// The archive is a tar: "events.jsonl", the events, one a line, as the store gave them; then each state file under
// "files" and its full path. A backup goes to a Target: a Folder on this machine, or S3, storage that speaks S3's
// protocol, signed with Signature Version 4.
//
// # Restoring
//
// Restore checks the whole archive and reads the ban list before it writes anything, puts each state file back at its
// path, then imports the events into the store, but none the ban list bans. Every way a relay removes an event leaves
// a ban: a takedown bans the event's address and ID, a rejection its ID, a hold keeps it from being served, and a key
// that vanished bans its events dated before it did. So checking the import against the ban list brings back no
// removed listing, whatever the backup's age, and a ban list newer than the backup, kept elsewhere, covers what was
// removed since. A restore never replaces a state file that's there and differs from the backup's copy, since that
// would lose what was written to it since, such as a ban: an operator moves such a file aside to replace it, and
// moves a newer ban list to its path once the restore is done. A dry run checks and counts as a restore does, and
// writes nothing.
//
// # Sealing
//
// A backup is sealed with HPKE (RFC 9180) in its base mode, DHKEM(X25519, HKDF-SHA256), HKDF-SHA256 and AES-256-GCM,
// to the backup key: the server holds only the key's public half, so it can make backups and can't open them. Each
// half is in a key file of its own, read through package keyfile, as 64 hex digits and a newline.
//
// The sealed form starts with the line "relay-backup 1" and the 32 bytes of the encapsulated key. Then come the
// archive's bytes in parts of 64 KiB, the last part shorter or empty: each part is a flag, 0 for a part with more
// after it and 1 for the last, its length as 4 bytes, big-endian, and its bytes sealed by one HPKE context, which
// numbers the parts in order, with the flag as the data each part is bound to. The context's info is
// "relay-backup 1", a zero byte and the backup's name, so a backup opens under its own name alone, and one put in
// another's place, older or newer, doesn't open. A part changed, moved, left out or added after the last, or a
// backup that ends before its last part, opens no further.
//
// HPKE's base mode hides a backup; it doesn't prove who made it, since anyone who has the public half can seal one.
// So a restore takes nothing on trust from what it opens: it writes only the files its operator names, and imports
// only lines that read as events.
//
// Level: organism.
package backup
