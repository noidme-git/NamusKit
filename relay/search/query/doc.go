// Package query reads a search request (NIP-50) as a search relay's index asks it. A Cursor is where a page of
// results ended, written as after:'s token: opaque to clients, and only a position, so a forged one only moves the
// page.
//
// It works on values only: no I/O, no clock and no logging.
//
// Level: atom.
package query
