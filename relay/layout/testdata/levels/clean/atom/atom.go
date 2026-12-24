// Package atom is a fixture atom: values and parsers, with no I/O and no clock reads.
//
// Level: atom.
package atom

import (
	"io/fs"
	"net/netip"
	"net/url"
	"strings"
	"time"
)

// Parse reads an address.
func Parse(s string) (netip.Addr, error) { return netip.ParseAddr(strings.TrimSpace(s)) }

// Link reads a link.
func Link(s string) (*url.URL, error) { return url.Parse(s) }

// Window is a duration, as a value.
func Window(d time.Duration) time.Duration { return d }

// Names lists a file system's top-level names, through the interface it was given.
func Names(fsys fs.FS) ([]fs.DirEntry, error) { return fs.ReadDir(fsys, ".") }
