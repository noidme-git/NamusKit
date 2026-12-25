// Package reader reads secrets' files itself, past keyfile's checks.
//
// Level: organism.
package reader

import (
	"os"

	"example.com/fixture/config"
	"example.com/fixture/instance"
)

// push reads the push key's file by its path.
func push(scope config.Scope) ([]byte, error) {
	return os.ReadFile(scope.Secrets["push-key"])
}

// every reads every secret the instance names.
func every(i instance.Instance) [][]byte {
	var all [][]byte
	for _, path := range i.Secrets {
		data, _ := os.ReadFile(string(path))
		all = append(all, data)
	}
	return all
}

// named reads the file of a secret a profile names.
func named(scope config.Scope, secret config.Secret) ([]byte, error) {
	path, found := scope.SecretPath(secret)
	if !found {
		return nil, os.ErrNotExist
	}
	return os.ReadFile(path)
}
