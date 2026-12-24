// Package shape holds a relay's write-policy rules about an event's shape, each one step of a profile's chain
// (package chain), made by the constructor Register adds to a profile's Registry from its options as the profile
// gives them:
//
//   - "kinds" takes only the kinds a relay lists, and refuses any other kind as blocked;
//   - "dates" takes an event only when its date is within its kind's window around the time the relay decides, so
//     a refusal of one dated too long ago, "[dates.past]", tells a client to make the event again;
//   - "size" takes an event only within its kind's limits: its size as JSON, its content's length in bytes or in code
//     points, and its tags' count, values and length, which a relay publishes so a client checks before it signs;
//   - "tags" takes an event only when its tags have its kind's shape: the names it requires, as many of each as it
//     allows, values its rules take (hex digits, an integer in a range, one of a list or a set, a whole match of an
//     RE2 pattern, a URL in a folder, a length), and other names only when the shape takes them;
//   - "expiry" takes an event only with an expiration (NIP-40) in its kind's window after the time the relay
//     decides, required where the window says, and never one already past.
//
// Each rule refuses in its options' words, or its own neutral ones, with the rule "<id>" or "<id>.<why>", so a client
// words the refusal in its user's language; a chain gives the rule to the sender only when its profile's reasons ask
// for rule references. The words never repeat what the event holds. A rule names no app: kinds, limits and words are
// its options'.
//
// A rule that reads some kinds lists them, and a kind no rule lists is one the rule has no opinion on. A rule's
// constructor refuses, each at its path under the rule's options, every fault it finds at once: among them a list of
// kinds that's empty, a kind outside NIP-01's 0 to 65,535, a kind one rule lists twice, and words a client can't read
// (profile.BadWords).
//
// A rule reads the time from the event's Input, and keeps no state between events. It does no I/O and no logging.
//
// Level: molecule.
package shape
