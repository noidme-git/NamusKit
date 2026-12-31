// Package zero sets a bound to nothing, and reads bodies of any size.
//
// Level: organism.
package zero

import (
	"net/http"
	"time"
)

// newServer makes a server whose read timeout is zero, which bounds nothing, and whose handler reads any body.
func newServer(handler http.Handler) *http.Server {
	return &http.Server{
		Handler:           handler,
		ReadHeaderTimeout: time.Second,
		ReadTimeout:       0,
		WriteTimeout:      time.Minute,
		IdleTimeout:       time.Minute,
		MaxHeaderBytes:    4096,
	}
}

// wrapped limits bodies, but on a handler no server takes.
func wrapped(handler http.Handler) http.Handler {
	return http.MaxBytesHandler(handler, 1024)
}
