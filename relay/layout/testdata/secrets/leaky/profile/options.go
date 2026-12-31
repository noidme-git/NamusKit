// Package profile hands a rule the path of its secret.
//
// Level: molecule.
package profile

import "example.com/fixture/config"

// Options are what a rule reads its settings from.
type Options struct {
	scope config.Scope
}

// Secret is the path of the file that holds secret.
func (o *Options) Secret(secret config.Secret) (string, bool) {
	file, named := o.scope.SecretPath(secret)
	return file, named
}

// Path gives the path straight back.
func (o *Options) Path(secret config.Secret) (string, bool) {
	return o.scope.SecretPath(secret)
}
