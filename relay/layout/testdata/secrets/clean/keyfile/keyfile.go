// Package keyfile reads secrets from their files, the one package that does.
//
// Level: organism.
package keyfile

import (
	"os"

	"example.com/fixture/config"
)

// Load reads the file that holds secret.
func Load(scope config.Scope, secret config.Secret) ([]byte, error) {
	path, named := scope.SecretPath(secret)
	if !named {
		return nil, os.ErrNotExist
	}
	return os.ReadFile(path)
}
