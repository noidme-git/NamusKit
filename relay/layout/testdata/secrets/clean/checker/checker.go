// Package checker checks that the instance names each secret a profile gives, and reads none.
//
// Level: atom.
package checker

import (
	"example.com/fixture/config"
	"example.com/fixture/instance"
)

// unknownSecret is a secret the instance doesn't name.
const unknownSecret = problem("a secret the instance doesn't name")

// problem is a refusal of the package's.
type problem string

// Error renders the refusal.
func (p problem) Error() string { return string(p) }

// check reports whether the instance names secret, dropping its path each way it can.
func check(scope config.Scope, secret config.Secret) error {
	if _, named := scope.SecretPath(secret); !named {
		return unknownSecret
	}
	var _, named = scope.SecretPath(secret)
	_, again := scope.SecretPath(secret)
	if !named || !again {
		return unknownSecret
	}
	return nil
}

// carry builds a scope of the paths it's given and one more, and reads none of them.
func carry(given map[string]string, extra string) config.Scope {
	scope := config.Scope{Secrets: given}
	scope.Secrets["extra"] = extra
	for name := range scope.Secrets {
		_ = name
	}
	return scope
}

// path makes a path of the instance's type, which names a file and reads no secret.
func path(text string) instance.Instance {
	return instance.Instance{Secrets: map[string]instance.SecretPath{"key": instance.SecretPath(text)}}
}
