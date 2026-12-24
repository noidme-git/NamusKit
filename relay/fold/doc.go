// Package fold folds text as the kit's apps fold it, so a word matches however it was typed: the one fold a relay's
// detectors and search read text through. It agrees with the kit's own fold, NamusKitCore's TextFolding with no
// locale, and with the kit's search's tokens, case for case on the kit's vectors, relay-vectors/fold.json and
// relay-vectors/tokens.json.
//
// Fold gives a Text: the folded text, and where each of its runes came from in the original, in UTF-8 bytes, so a
// finding in the folded text can point at what was written. Tokens gives a text's words and emoji, each with where
// it is and its key, and Key gives the key a word typed into a query is matched by. Pieces folds a text a character at
// a time, as the kit's text screen reads one, each piece knowing its character; Digit and IsLetterMarkOrNumber read
// what the screen asks of a folded character: the digit it stands for, and whether it's a letter, a mark or a number.
//
// The character data comes in two versions. Normalization Form KC is golang.org/x/text/unicode/norm's, which builds
// its Unicode 15.0.0 tables under Go 1.26 (its 17.0.0 ones need Go 1.27), so a character added since 15.0 with a
// compatibility form, such as an outlined letter, folds as itself until then. The rest (the classes, emoji, grapheme
// breaks and case folding) is tables.go, and the numeric values of digits other than decimal ones are digits.go, both
// generated from the Unicode Character Database 17.0.0, the version the kit's vectors were made with.
//
// Pure value code: it keeps no state, does no I/O and logs nothing.
//
// Level: atom.
package fold
