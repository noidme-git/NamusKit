// Package query reads a search request (NIP-50) as a search relay's index asks it. A Parser reads a filter's search
// text into a Query: its words and quoted phrases, keyed by a WordKeys function such as relay/fold's, so they match
// the keys an index gives documents' words, and its key:value extensions, sort:, price:, spec:, near:, within:,
// include: and after:. An extension it doesn't know is ignored, as NIP-50 says, and the filter's other conditions
// still apply. Limits bound the words, extensions and cells one query may hold, from the search relay's profile.
//
// NewArea turns near: and within: into the cells of one length that cover the circle: the finest length whose
// covering stays within the cell limit. A Cursor is where a page ended, written as after:'s token: opaque to clients,
// and only a position, so a forged one only moves the page.
//
// A Query and an Area show only as counts, in every form fmt, an encoder or a structured log writes them, so a log
// never holds a query's words, cells or authors.
//
// It works on values only: no I/O, no clock and no logging.
//
// Level: atom.
package query
