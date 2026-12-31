// Package layout holds the module's layout tests and no code of its own. Each test reads the module's files and
// fails when the tree breaks a rule every package keeps: the levels and what each may use, the dependencies the
// module may have, that no package keeps state of its own, that every HTTP server bounds what a client may hold of
// it, that only keyfile reads a secret's path, that only control listens on a Unix socket, that every map an
// organism keeps says what bounds it, what the public tree may never carry, and that a Go test reads each area of
// the kit's vectors. Each test file's comment names its rules.
//
// The tests read the tree from this folder, so run them with the rest of the module: go test ./relay/... from the
// repository's root, or go test ./... from relay.
//
// Level: organism.
package layout
