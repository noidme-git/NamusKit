package checker

import (
	"os"
	"testing"

	"example.com/fixture/config"
)

// A test reads a secret's path as it likes: the rule reads only a package's non-test files.
func TestTheFileIsThere(t *testing.T) {
	scope := config.Scope{Secrets: map[string]string{"key": t.TempDir() + "/key"}}
	if _, err := os.Stat(scope.Secrets["key"]); err == nil {
		t.Error("a key file before the test made one")
	}
	path, _ := scope.SecretPath(config.Secret{})
	_ = path
}
