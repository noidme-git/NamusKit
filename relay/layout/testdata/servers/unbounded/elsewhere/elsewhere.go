// Package elsewhere makes a server within every bound, but not through the one package that makes servers.
//
// Level: organism.
package elsewhere

import (
	"net/http"
	"time"
)

// newServer makes a bounded server of its own.
func newServer(handler http.Handler) *http.Server {
	return &http.Server{
		Handler:           http.MaxBytesHandler(handler, 1<<20),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       time.Minute,
		WriteTimeout:      time.Minute,
		IdleTimeout:       2 * time.Minute,
		MaxHeaderBytes:    16 << 10,
	}
}
