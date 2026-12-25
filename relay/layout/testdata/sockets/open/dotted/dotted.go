// Package dotted imports net with a dot, which hides its listeners from the rule.
//
// Level: organism.
package dotted

import . "net"

// listen listens on a Unix socket the rule can't see.
func listen(path string) (Listener, error) {
	return Listen("unix", path)
}
