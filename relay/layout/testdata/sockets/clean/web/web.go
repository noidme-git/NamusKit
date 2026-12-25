// Package web listens on TCP, which the rule leaves to it.
//
// Level: organism.
package web

import (
	"context"
	"net"
)

// listen listens on address over TCP.
func listen(ctx context.Context, address string) (net.Listener, error) {
	if listener, err := net.Listen("tcp", address); err == nil {
		return listener, nil
	}
	var config net.ListenConfig
	return config.Listen(ctx, "tcp6", address)
}
