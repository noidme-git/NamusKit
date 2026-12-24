// Package wrap carries one key's private mail as NIP-59 gift wraps: a Mailbox holds one key in a seal.KeyHolder, the
// key of one of a relay's roles (its operator's, which signs notices, or the key it takes reports at), opens the gift
// wraps made for that key, wraps messages from it to other keys, and seals bytes from it to another key with NIP-44.
// It fills contract.Mailbox, the seam a relay's services take, so a command gives each role's service a Mailbox of
// that role's key, and the key never leaves its holder.
//
// A gift wrap has three layers. The rumor is the message: an event its author doesn't sign, so it proves nothing if it
// leaks. The seal, of kind 13, holds the rumor encrypted to the recipient, and the sender signs it. The wrap, of kind
// 1059, holds the seal encrypted to the recipient again, under a key made for that wrap alone, which signs it, so it
// names no sender, and names the recipient in its one p tag. The seal and the wrap are each dated a random time up to
// two days before now, as NIP-59 suggests, so their dates don't tell when the rumor was written.
//
// Opening checks each layer before it reads the next, and refuses at the first that fails: the wrap's kind; its size,
// before anything in it is hashed or decrypted; its one p tag; its ID and signature; the seal's kind, that it has no
// tags, and its ID and signature; and that the rumor's author is the key that signed the seal, so no one passes a rumor
// off as another's. Its errors name the layer and the problem, never what a layer holds.
//
// It's a molecule: it reads its randomness from the io.Reader it's given and the time from the func() time.Time it's
// given, does no I/O and logs nothing.
//
// Level: molecule.
package wrap
