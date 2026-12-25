// Package nip11 writes a relay's information document (NIP-11) from plain values: what the relay is, the NIPs it
// supports, and its limitation, the limits a client keeps to so that it isn't refused. A relay, a gate in front of
// one and a search relay each publish theirs through it, filled from the same values that set their limits, so a
// relay publishes no limit it doesn't keep.
//
// A value left at zero is left out of the document, never guessed: a client then falls back to its own. Beside
// NIP-11's own limits a limitation carries three fields a client reads in the same object: max_filters, the most
// filters one request holds, which an earlier NIP-11 named and relays still publish; and two extensions,
// max_filter_values, the most values one filter holds across all its lists, and write_buckets, how fast one network
// and one key may write.
// A value that can't be a limit, such as a number below zero, is refused rather than written. Keys are written
// sorted, so the same values always give the same bytes.
//
// It works on values only: no I/O, no clock and no logging.
//
// Level: atom.
package nip11
