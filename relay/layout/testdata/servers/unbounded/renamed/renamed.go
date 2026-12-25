// Package renamed imports net/http by another name, and leaves bounds out.
//
// Level: organism.
package renamed

import (
	"time"

	web "net/http"
)

// newServer makes a server with no idle timeout, whose handler limits nothing.
func newServer(handler web.Handler) *web.Server {
	return &web.Server{
		Handler:           handler,
		ReadHeaderTimeout: time.Second,
		ReadTimeout:       time.Minute,
		WriteTimeout:      time.Minute,
		MaxHeaderBytes:    4096,
	}
}

// serve serves on a server net/http makes, by the name the file gives the package.
func serve(handler web.Handler) error {
	return web.ListenAndServe(":8080", handler)
}
