// Package shape holds a relay's write-policy rules about an event's shape, each one step of a profile's chain
// (package chain), made by the constructor Register adds to a profile's Registry from its options as the profile
// gives them:
//
//   - "kinds" takes only the kinds a relay lists, and refuses any other kind as blocked;
//   - "dates" takes an event only when its date is within its kind's window around the time the relay decides, so
//     a refusal of one dated too long ago, "[dates.past]", tells a client to make the event again;
//   - "size" takes an event only within its kind's limits: its size as JSON, its content's length in bytes or in code
//     points, and its tags' count, values and length, each measured so a relay can publish it as it is;
//   - "tags" takes an event only when its tags have its kind's shape: the names it requires, as many of each as it
//     allows, values its rules take (hex digits, an integer in a range, one of a list or a set, a whole match of an
//     RE2 pattern, a URL in a folder, a length), and other names only when the shape takes them;
//   - "expiry" takes an event only with an expiration (NIP-40) in its kind's window after the time the relay
//     decides, required where the window says, and never one already past;
//   - "deletion" takes a deletion (NIP-09, kind 5) only when it names what it deletes, by an event's ID or an
//     address, and as its options ask: by address only its author's own, and in its k tags only kinds it may delete,
//     never a deletion's own.
//
// Each rule refuses in its options' words, or its own neutral ones, with the rule "<id>" or "<id>.<why>", so a client
// words the refusal in its user's language; a chain gives the rule to the sender only when its profile's reasons ask
// for rule references. The words never repeat the event's text: only a kinds refusal names something of the event's,
// its kind, a number. A refusal's field is "content", "expiration", a tag's name its options give, or the a or k a
// deletion names what it deletes in, never one the event chose. A rule names no app: kinds, limits and words are its
// options'.
//
// Every rule but kinds and deletion reads only the events of the kinds its options list, one set of options to a
// kind, and has no opinion on any other; deletion reads only deletions. A rule's constructor refuses, each at its path
// under the rule's options, every fault it finds at once: among them a list of kinds that's empty, a kind outside
// NIP-01's 0 to 65,535, a kind one rule lists twice, and words a client can't read (profile.BadWords).
//
// A rule reads the time from the event's Input, and keeps no state between events. It does no I/O and no logging.
//
// Level: molecule.
package shape
