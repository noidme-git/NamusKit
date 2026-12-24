// Package detect finds what a relay's write policy screens text for, such as contact details (long numbers in any
// script or spelled out, links and email addresses), each with its class and where it is in the text.
//
// It reads the kit's text screen format: the one document an app's screen (NamusKitModeration's TextScreen) and a
// relay read, so a phone and a relay find the same things in the same text. Read reads a screen from its document,
// strictly, and refuses one that breaks the format with the problem and the JSON Pointer the kit gives. The kit's
// relay vectors, relay-vectors/text-screen.json, hold documents, texts and what the kit finds in them.
//
// A text is read as the format says: each character folded alone (package fold's Pieces), then read as digits, parts
// of words and separators. Every detector reads it from left to right without backtracking, and only a text's first
// maxLength characters are read, so a text made to be slow can't hold up the write policy, which the relay waits on.
// The detectors, their lists and their limits are the document's: this package holds no app's numbers, endings,
// hosts or words.
//
// Pure value code: it keeps no state between calls, does no I/O and logs nothing, least of all the text it reads.
//
// Level: molecule.
package detect
