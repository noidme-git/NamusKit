// Package wrap carries one key's private mail as NIP-59 gift wraps: a Mailbox holds one key in a seal.KeyHolder,
// wraps messages from that key to other keys, and opens the gift wraps made for it.
//
// A gift wrap has three layers. The rumor is the message: an event its author doesn't sign, so it proves nothing if it
// leaks. The seal, of kind 13, holds the rumor encrypted to the recipient, and the sender signs it. The wrap, of kind
// 1059, holds the seal encrypted to the recipient again, under a key made for that wrap alone, which signs it, so it
// names no sender, and names the recipient in its one p tag. The seal and the wrap are each dated a random time up to
// two days before now, as NIP-59 suggests, so their dates don't tell when the rumor was written.
//
// It's a molecule: it reads its randomness from the io.Reader it's given and the time from the func() time.Time it's
// given, does no I/O and logs nothing.
//
// Level: molecule.
package wrap
