// Package open serves with no bounds at all.
//
// Level: organism.
package open

import "net/http"

// newServer makes a server that bounds nothing a client sends.
func newServer(handler http.Handler) *http.Server {
	return &http.Server{Handler: handler}
}
