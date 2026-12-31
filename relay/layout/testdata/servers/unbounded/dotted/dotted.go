// Package dotted imports net/http with a dot, which hides its servers from the rule.
//
// Level: organism.
package dotted

import . "net/http"

// newServer makes a server the rule can't tell from a type of the package's own.
func newServer(handler Handler) *Server {
	return &Server{Handler: handler}
}
