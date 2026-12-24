// Package query reads a search request (NIP-50) as a search relay's index asks it.
//
// NewArea turns near: and within: into the cells of one length that cover the circle: the finest length whose
// covering stays within the cell limit. A Cursor is where a page ended, written as after:'s token: opaque to clients,
// and only a position, so a forged one only moves the page.
//
// It works on values only: no I/O, no clock and no logging.
//
// Level: atom.
package query
