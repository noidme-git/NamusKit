// Package backup backs up a relay and restores it: the events it keeps for good, and the files that hold its state,
// sealed to a backup key whose private half its operator keeps off the server.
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
