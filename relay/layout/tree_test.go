package layout

import (
	"os"
	"path/filepath"
)

// The module's path, as go.mod declares it and every package in it is imported by.
const modulePath = "github.com/noidme-git/NamusKit/relay"

// The Go version the module is written for, as go.mod and go.work declare it.
const goVersion = "1.26"

// The module's root, relay/, seen from this package's folder, where go test runs its tests.
const moduleRoot = ".."

// problem is one way the tree breaks a layout rule: where (a file and line, or a package's folder), which rule, and
// what broke it (an import path, a call, a directive). It never holds a file's contents.
type problem struct {
	at, rule, what string
}

// String renders the problem as one line of a test's failure.
func (p problem) String() string {
	return p.at + ": " + p.rule + ": " + p.what
}

// readFile reads a file under the module's root, given with slashes.
func readFile(name string) (string, error) {
	data, err := os.ReadFile(filepath.Join(moduleRoot, filepath.FromSlash(name)))
	return string(data), err
}
