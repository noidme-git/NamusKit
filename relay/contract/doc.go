// Package contract holds the seams a relay's services meet each other and the outside world at, and the values that
// cross them, so each service builds and is tested on its own, with fakes, before the parts behind its seams exist:
//
//   - Classifier, which checks a blob for content no server may serve (BlobRef in, SafetyVerdict out);
//   - CachePurger, which drops copies of URLs a cache in front of a server keeps;
//   - PushProvider, which delivers one push to one device (Notification in, PushResult out);
//   - Step, one idempotent step of a plan, which a plan's executor records as it runs it;
//   - Mailbox, one key role's private mail (NIP-59 gift wraps and NIP-44 payloads), whose key never leaves its holder;
//   - KnownKeys, which says whether the relay knows a key, as a server that takes uploads only from such keys asks;
//   - the orders a relay's moderation gives the services that keep copies of what the relay holds, which a control
//     socket carries: Evicter, which drops what an Eviction names; BlobRemover, which deletes or quarantines a blob;
//     Reconciler, which drops what the relay's store no longer holds; and HealthReporter, which says how a service
//     is doing (Health);
//   - TicketDraft, what a service writes down for a moderator to look at, with the Refs it names, read and written
//     as strict JSON.
//
// A seam's implementations that do I/O are organisms, and a pure one may be a molecule, as wrap.Mailbox is; only a
// command wires the real ones in, and contracttest holds one of each for tests. This package holds values and
// interfaces only: no I/O, no clock and no logging.
//
// Level: atom.
package contract
