// Package config reads the values a relay's profiles and instance files share. Each is a type that decodes itself,
// so a document read with strict refuses a bad one at its JSON path, with a problem that says what the value must
// be and never repeats it:
//
//   - Duration, a span of time as text: a whole number and one unit, s, m, h or d ("15m", "30d");
//   - Size, a size as a whole number of bytes (16384);
//   - Ref, "@name": one of the profile's sets, or a list file beside the profile ("@lists/prohibited.hi");
//   - Secret, "#secret:name": one of the instance's secret paths.
//
// IsName and IsRelativePath are the one rule for the plain names and relative paths those files give, which every
// package that reads one checks them with; IsAbsolutePath and Overlaps are the one rule for the folders and files on
// a host they give, and IsHostname for their hostnames. A Scope resolves a profile's references. A secret's value never sits in a
// profile or an instance file, only the name of the file that holds it: RefuseInlineKeys refuses a value shaped like
// a key wherever a document gives it.
//
// Level: atom.
package config

import "github.com/noidme-git/NamusKit/relay/strict"

// What config refuses a value with. Each says what the value must be, never what it was: a refused value may be a
// secret.
const (
	// BadDuration is text that isn't a Duration.
	BadDuration strict.Problem = "not a duration: a whole number and s, m, h or d"
	// BadSize is a value that isn't a Size.
	BadSize strict.Problem = "not a size: a whole number of bytes"
	// BadRef is text that isn't a Ref.
	BadRef strict.Problem = `not a reference: "@" and a set's name or a list file's path beside the profile`
	// BadSecret is text that isn't a Secret.
	BadSecret strict.Problem = `not a secret: "#secret:" and a name`
	// UnknownSecret is a Secret whose name the instance doesn't give.
	UnknownSecret strict.Problem = "a secret the instance doesn't name"
	// InlineKey is a value shaped like a key, written where only a reference to it may go.
	InlineKey strict.Problem = "a key-shaped value: name a secret's path with #secret:name, or keys in a list file"
)
