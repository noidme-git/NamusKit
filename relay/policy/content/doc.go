// Package content holds a relay's write-policy rule about what events say: one step of a profile's chain (package
// chain), made by the constructor Register adds to a profile's Registry, from its options as the profile gives them,
// as "content".
//
// The rule reads the fields its options name for each kind of event (KindFields): an event's content; the first value
// of each tag of a name, such as a listing's title; and, for a kind whose content is a JSON object of metadata, such
// as a profile's (kind 0), the text some of its keys give. It reads them with a text screen (package detect), from
// the document its options name: each field alone, or, for a kind whose fields it joins, all as one text, so what a
// person splits between fields is found. What it does with each class of what the screen finds is its options' to say
// (ClassAction):
//
//   - reject refuses the event, and shadow refuses it while its sender is told it was stored;
//   - hold keeps it for a moderator, unless a moderator approved it, which its chain sees to;
//   - flag accepts it and, once its chain has, opens a ticket draft (contract.TicketDraft) about it for a moderator,
//     one for each class and field;
//   - and a class its options don't name does nothing.
//
// The screen's findings come in the order they start, field by field, and the first whose class refuses, outright or
// in silence, decides; else the first that holds does; else the event is accepted, with its flags. An entry may name
// the only fields it reads its classes in, such as a profile's names for reserved names, and keys it exempts, such as
// the operators', whose events it reads as if it weren't there.
//
// The screen gives the rule only the findings an entry acts on, so however many it passes over, of a class no entry
// names, outside its entry's fields or from a key its entry exempts, they don't count toward the screen's maxFindings.
// An event the screen didn't read whole, a field longer than its maxLength or more findings than its maxFindings, is
// held for a moderator as unscreened, as in "restricted: held for review [hold.content.unscreened]", rather than for
// a class it found, unless what the screen did read refuses it: what the screen left unread or out may be anything.
//
// It reads metadata only from content that is one whole JSON object, with nothing before or after it but JSON's white
// space. Another reader may read other content otherwise, as one skips a byte order mark and one reads UTF-16, and
// show a name the rule never saw, so the rule refuses such an event, from any key, in its own words, as in
// "invalid: this text isn't allowed [content.metadata@content]".
//
// Nothing it answers repeats what the event holds, as a reason's words never do (nostr.Reason): a refusal gives its
// entry's words, or the rule's own, and the rule "<id>.<class>" with the field, as in
// "invalid: contact details aren't allowed [content.contact@content]"; a hold names the class alone, or unscreened,
// as in "restricted: held for review [hold.content.listed]"; and a draft names the event, the rule and the field, the
// event's author and, when a draft has room for it, its address, never the text a detector matched, so neither its
// sender nor a draft that leaks tells which words matched.
//
// The rule keeps nothing between events but the flags it found in the event its chain decides, which it drafts only
// once its chain accepts that event. It does no I/O and no logging: it hands each draft to the func the program gives
// Register, such as one that writes it to the moderation worker's spool (package spool).
//
// Level: molecule.
package content
