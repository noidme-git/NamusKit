// Package webfolder tells whether an address a client loads, such as a photo's URL an event gives, is in a server's
// folder: a URL an operator names, ending in a slash, such as "https://blobs.example.org/photos/". An address that
// starts with a folder is in it only while a client keeps it there as it reads and resolves it, as the URL standard
// browsers follow (WHATWG's) does: a backslash reads as a slash, a dot segment in the path ("." or "..", plain or in
// percents) is resolved away, out of the folder by "..", and a space or a control character at either end is dropped,
// so ".. " at the end resolves as "..". The package refuses each of these wherever it finds it, and reads a path's
// segments with its percents decoded, so "%2f" splits one: it refuses more than a client resolves away, never less.
//
// Every rule that takes an address only in a folder asks a Folder, so they all keep an address in the same place.
// Pure value code: no state, no I/O and no logging.
//
// Level: atom.
package webfolder

import (
	"net/url"
	"strings"
)

// Folder is a server's folder: a URL with a scheme and a host, no user, no query and no fragment, ending in a slash,
// which a client reads as it's written, so an address it holds is on that server, in that folder. Parse makes one;
// the zero Folder is none, and holds no address.
type Folder struct {
	prefix string
	scheme string
}

// Parse reads prefix as a server's folder, and reports whether it is one: a URL with a scheme and a host, no user, no
// query and no fragment, ending in a slash, with no backslash, no space and no dot segment in its path.
func Parse(prefix string) (Folder, bool) {
	address, isKept := read(prefix)
	if !isKept || address.Scheme == "" || address.Host == "" || address.User != nil || address.Opaque != "" ||
		strings.ContainsAny(prefix, "?#") || !strings.HasSuffix(prefix, "/") {
		return Folder{}, false
	}
	return Folder{prefix: prefix, scheme: address.Scheme}, true
}

// Holds reports whether address is in the folder: it starts with the folder, reads as a URL, and a client keeps it in
// the folder as it reads it, since it has no backslash, no space and no dot segment in its path.
func (f Folder) Holds(address string) bool {
	if f.prefix == "" || !strings.HasPrefix(address, f.prefix) {
		return false
	}
	_, isKept := read(address)
	return isKept
}

// Scheme is the folder's scheme, in lowercase, as in "https".
func (f Folder) Scheme() string {
	return f.scheme
}

// String is the folder as Parse was given it.
func (f Folder) String() string {
	return f.prefix
}

// read reads text as a URL, and reports whether a client keeps it as it's written: it reads as one (so it has no
// control character, which url.Parse refuses), has no backslash and no space, and its path, decoded, has no segment
// "." or "..".
func read(text string) (*url.URL, bool) {
	address, err := url.Parse(text)
	if err != nil || strings.ContainsAny(text, `\ `) {
		return nil, false
	}
	for segment := range strings.SplitSeq(address.Path, "/") {
		if segment == "." || segment == ".." {
			return nil, false
		}
	}
	return address, true
}
