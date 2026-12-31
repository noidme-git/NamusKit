package config

import (
	"net/netip"
	"net/url"
	"path"
	"strings"
)

// The longest plain name and the longest app's name, in bytes.
const (
	longestName    = 64
	longestAppName = 32
)

// The longest hostname and label DNS allows (RFC 1035).
const (
	longestHostname = 253
	longestLabel    = 63
)

// IsName reports whether text is a plain name, as a file the relay reads gives one: 1 to 64 ASCII letters, digits,
// ".", "_" and "-", starting with a letter or a digit, so it can't name a hidden file, read as an option, or climb
// out of a folder it names. An instance's name is a plain name, and so are a pinned release's version and a secret's
// name in "#secret:name". An app's name has a narrower rule of its own, IsAppName.
func IsName(text string) bool {
	if text == "" || len(text) > longestName || !isAlphanumeric(text[0]) {
		return false
	}
	for _, c := range []byte(text) {
		if !isAlphanumeric(c) && c != '.' && c != '_' && c != '-' {
			return false
		}
	}
	return true
}

// IsAppName reports whether text is an app's name, as the modules several apps share know each app by: a lower-case
// ASCII letter, then up to 31 lower-case letters, digits and "-". The instance file's apps of a shared module, the
// blob server's namespaces and the push relay's profiles all take names by this one rule, so a name one of them
// takes, the others take too. Every app's name is also a plain name (IsName).
func IsAppName(text string) bool {
	if text == "" || len(text) > longestAppName || text[0] < 'a' || text[0] > 'z' {
		return false
	}
	for _, c := range []byte(text) {
		if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '-') {
			return false
		}
	}
	return true
}

// IsRelativePath reports whether text is a relative path the relay reads beside a file that names it: plain names
// joined by single slashes, with none at either end, so it stays inside that file's folder. A profile's path in an
// instance file is one, and so is a list file's path in "@lists/name".
func IsRelativePath(text string) bool {
	for element := range strings.SplitSeq(text, "/") {
		if !IsName(element) {
			return false
		}
	}
	return true
}

// IsAbsolutePath reports whether text is the path of a folder or a file on a host, as a file the relay reads gives
// one: absolute, other than the root, written as path.Clean writes it, with no control characters. So a path has one
// spelling, which Overlaps can compare, and no folder is the root, which would hold every folder a module can write.
// A module's data folder is one, and so are a backup's folder, a blob store's root and a secret's file.
func IsAbsolutePath(text string) bool {
	return text != "/" && strings.HasPrefix(text, "/") && path.Clean(text) == text && !hasControl(text)
}

// Overlaps reports whether two folders, as IsAbsolutePath takes them, are one folder or one holds the other, so that
// what is kept in one would mix with what is kept in the other. It compares them as written, byte for byte: a folder
// whose name only starts as another's, such as /srv/relay-gate beside /srv/relay, doesn't overlap it.
func Overlaps(a, b string) bool {
	return a == b || strings.HasPrefix(a, b+"/") || strings.HasPrefix(b, a+"/")
}

// IsHostname reports whether text is a hostname, as a file the relay reads gives one: up to 253 characters of DNS
// labels between dots, in lower case, each 1 to 63 letters, digits and "-" that neither starts nor ends with "-",
// and the last not all digits (RFC 3696, section 2), so an IPv4 address isn't one. It has no port, final dot or
// wildcard. A single label, such as a name on a local network, is a hostname; a file that wants a name under a
// domain also checks for a dot.
func IsHostname(text string) bool {
	if text == "" || len(text) > longestHostname {
		return false
	}
	labels := strings.Split(text, ".")
	for _, label := range labels {
		if label == "" || len(label) > longestLabel || label[0] == '-' || label[len(label)-1] == '-' {
			return false
		}
		for _, c := range []byte(label) {
			if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '-') {
				return false
			}
		}
	}
	return strings.Trim(labels[len(labels)-1], "0123456789") != ""
}

// IsServiceURL reports whether text is a URL a program of the relay sends requests to, as a file the relay reads
// gives one, such as a webhook's, a canary's or an alert's: https, or http only to a loopback address written as one,
// so cleartext goes no further than the machine, as package ws takes ws:// only to one; with a host, and no user
// info, fragment or opaque part. A program that sends to one follows no redirect, which would take its request where
// this rule doesn't let it go.
func IsServiceURL(text string) bool {
	parsed, err := url.Parse(text)
	if err != nil || parsed.User != nil || parsed.Opaque != "" || parsed.Hostname() == "" ||
		strings.ContainsRune(text, '#') {
		return false
	}
	switch parsed.Scheme {
	case "https":
		return true
	case "http":
		address, err := netip.ParseAddr(parsed.Hostname())
		return err == nil && address.IsLoopback()
	}
	return false
}

// isAlphanumeric reports whether a byte is an ASCII letter or digit.
func isAlphanumeric(c byte) bool {
	return c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9'
}

// hasControl reports whether text holds an ASCII control character.
func hasControl(text string) bool {
	return strings.ContainsFunc(text, func(r rune) bool { return r < ' ' || r == 0x7f })
}
