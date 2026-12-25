// Package config resolves a profile's secrets to the paths of the files that hold them.
//
// Level: atom.
package config

// Secret names one of the instance's secrets.
type Secret struct {
	name string
}

// Scope holds the paths of the instance's secrets, by name.
type Scope struct {
	Secrets map[string]string
}

// SecretPath is the path of the file that holds secret; false when the instance doesn't name it.
func (s Scope) SecretPath(secret Secret) (string, bool) {
	path, named := s.Secrets[secret.name]
	return path, named
}
