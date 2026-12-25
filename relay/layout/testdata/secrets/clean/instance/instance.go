// Package instance names the paths of an instance's secrets, and carries them into a scope.
//
// Level: atom.
package instance

import "example.com/fixture/config"

// SecretPath is the path of the file that holds one of the instance's secrets.
type SecretPath string

// Instance is an instance file.
type Instance struct {
	Secrets map[string]SecretPath
}

// Scope carries the instance's secret paths into the scope its profiles resolve against.
func (i Instance) Scope() config.Scope {
	secrets := make(map[string]string, len(i.Secrets))
	for name, path := range i.Secrets {
		secrets[name] = string(path)
	}
	return config.Scope{Secrets: secrets}
}
