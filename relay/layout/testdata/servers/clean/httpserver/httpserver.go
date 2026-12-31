// Package httpserver serves HTTP within every bound: the one package that makes a server.
//
// Level: organism.
package httpserver

import (
	"net/http"
	"time"
)

// maxBody is the largest request body the service reads.
const maxBody = 1 << 20

// newServer makes the server that answers with handler, bounding what each client may hold of it.
func newServer(handler http.Handler) *http.Server {
	return &http.Server{
		Handler:           http.MaxBytesHandler(handler, maxBody),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       time.Minute,
		WriteTimeout:      time.Minute,
		IdleTimeout:       2 * time.Minute,
		MaxHeaderBytes:    16 << 10,
	}
}

// serve answers on a server that sets its bounds where they're needed.
func serve(handler http.Handler, timeout time.Duration) error {
	server := newServer(handler)
	server.ReadTimeout = timeout
	return server.ListenAndServe()
}
