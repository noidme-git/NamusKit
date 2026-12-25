// Package helpers serves on servers that can't show their bounds.
//
// Level: organism.
package helpers

import (
	"net"
	"net/http"
)

// plain is a server declared with no value, whose fields are all zero.
var plain http.Server

// serve serves on the servers net/http makes, which bound nothing.
func serve(listener net.Listener, handler http.Handler) error {
	if err := http.ListenAndServe(":8080", handler); err != nil {
		return err
	}
	if err := http.ListenAndServeTLS(":8443", "cert.pem", "key.pem", handler); err != nil {
		return err
	}
	if err := http.ServeTLS(listener, handler, "cert.pem", "key.pem"); err != nil {
		return err
	}
	return http.Serve(listener, handler)
}

// made is a server made empty, to be filled in later.
func made() *http.Server {
	server := new(http.Server)
	var local http.Server
	_ = local
	return server
}
