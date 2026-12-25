package config

import (
	"path"
	"slices"
	"strings"
)

// Ref is a reference to one of a profile's sets, or to a list file beside the profile, written "@" and a name:
// "@listing", "@lists/prohibited.hi". The name is a relative path, as IsRelativePath takes one: plain names joined by
// slashes, which stays inside the profile's folder. The zero Ref, which a field a document leaves out holds, names
// nothing.
type Ref struct {
	name string
}

// UnmarshalText reads a Ref, and refuses any other text with BadRef.
func (r *Ref) UnmarshalText(text []byte) error {
	name, isRef := strings.CutPrefix(string(text), "@")
	if !isRef || !IsRelativePath(name) {
		return BadRef
	}
	r.name = name
	return nil
}

// Secret names one of the instance's secret paths, written "#secret:" and a plain name, as IsName takes one:
// "#secret:push-key". A secret's value is never written in a profile or an instance file, only this name, which the
// instance maps to the path of the file that holds the value. The zero Secret names nothing.
type Secret struct {
	name string
}

// UnmarshalText reads a Secret, and refuses any other text, a value or a path written in its place included, with
// BadSecret.
func (s *Secret) UnmarshalText(text []byte) error {
	name, isSecret := strings.CutPrefix(string(text), "#secret:")
	if !isSecret || !IsName(name) {
		return BadSecret
	}
	s.name = name
	return nil
}

// Scope is what one profile's references resolve against: where the profile is, its sets, and the instance's
// secrets.
type Scope struct {
	// Profile is the profile file's path, with slashes, in the file system its loader reads it from.
	Profile string
	// Sets names the profile's sets.
	Sets []string
	// Secrets maps the name of each of the instance's secrets to the path of the file that holds it.
	Secrets map[string]string
}

// Target is what a Ref names: one of the profile's sets, or a list file. At most one of its fields is set, and
// neither for the zero Ref.
type Target struct {
	// Set is the name of the profile's set the reference names.
	Set string
	// File is the list file's path, with slashes, beside the profile in its file system.
	File string
}

// Resolve finds what a reference names: the profile's set of that name, or else the list file at that path in the
// profile's folder.
func (s Scope) Resolve(r Ref) Target {
	switch {
	case r.name == "":
		return Target{}
	case slices.Contains(s.Sets, r.name):
		return Target{Set: r.name}
	}
	return Target{File: path.Join(path.Dir(s.Profile), r.name)}
}

// SecretPath finds the path of the file that holds a secret. It refuses with UnknownSecret a secret the instance
// doesn't name, and the zero Secret. Package keyfile alone reads the file, and so alone keeps the path; any other
// package calls SecretPath only to learn whether the instance names a secret, and drops the path, as the layout
// tests check.
func (s Scope) SecretPath(secret Secret) (string, error) {
	file, isNamed := s.Secrets[secret.name]
	if secret.name == "" || !isNamed {
		return "", UnknownSecret
	}
	return file, nil
}
