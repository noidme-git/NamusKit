package config

import (
	"io/fs"
	"path"
	"slices"
	"strings"
)

// Ref is a reference to one of a profile's sets, or to a list file beside the profile, written "@" and a name:
// "@listing", "@lists/prohibited.hi". The name is a relative path with slashes, of ASCII letters, digits, ".", "_"
// and "-", that stays inside the profile's folder: no "..", "." or empty element, and no slash at either end. The
// zero Ref, which a field a document leaves out holds, names nothing.
type Ref struct {
	name string
}

// UnmarshalText reads a Ref, and refuses any other text with BadRef.
func (r *Ref) UnmarshalText(text []byte) error {
	name, isRef := strings.CutPrefix(string(text), "@")
	if !isRef || !isName(name, true) {
		return BadRef
	}
	r.name = name
	return nil
}

// Secret names one of the instance's secret paths, written "#secret:" and a name of ASCII letters, digits, ".", "_"
// and "-": "#secret:push-key". A secret's value is never written in a profile or an instance file, only this name,
// which the instance maps to the path of the file that holds the value. The zero Secret names nothing.
type Secret struct {
	name string
}

// UnmarshalText reads a Secret, and refuses any other text, a value or a path written in its place included, with
// BadSecret.
func (s *Secret) UnmarshalText(text []byte) error {
	name, isSecret := strings.CutPrefix(string(text), "#secret:")
	if !isSecret || !isName(name, false) {
		return BadSecret
	}
	s.name = name
	return nil
}

// isName reports whether text is a name a reference may give: ASCII letters, digits, ".", "_" and "-", and, where
// slashes may join a path's elements, a path that stays inside its folder.
func isName(text string, slashes bool) bool {
	if text == "" || text == "." || slashes && !fs.ValidPath(text) {
		return false
	}
	for _, c := range []byte(text) {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '.' || c == '_' ||
			c == '-' || slashes && c == '/') {
			return false
		}
	}
	return true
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
// doesn't name, and the zero Secret.
func (s Scope) SecretPath(secret Secret) (string, error) {
	file, isNamed := s.Secrets[secret.name]
	if secret.name == "" || !isNamed {
		return "", UnknownSecret
	}
	return file, nil
}
