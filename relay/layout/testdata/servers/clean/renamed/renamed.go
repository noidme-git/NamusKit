// Package renamed imports net/http by another name, and serves within every bound.
//
// Level: organism.
package renamed

import (
	"time"

	web "net/http"
)

// newServer makes the server that answers with handler.
func newServer(handler web.Handler, limit int64) *web.Server {
	return &web.Server{
		ReadHeaderTimeout: time.Second,
		ReadTimeout:       time.Minute,
		WriteTimeout:      time.Minute,
		IdleTimeout:       time.Minute,
		MaxHeaderBytes:    4096,
		Handler:           web.MaxBytesHandler(handler, limit),
	}
}

// Server is a type of its own, which the rule leaves alone.
type Server struct {
	Name string
}

// named makes one of the package's own servers.
func named() Server {
	return Server{Name: "search"}
}
