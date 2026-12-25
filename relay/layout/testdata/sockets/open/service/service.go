// Package service listens on Unix sockets of its own, which nothing keeps to its owner.
//
// Level: organism.
package service

import (
	"context"
	"net"
)

// listen listens on a Unix socket each way package net gives.
func listen(ctx context.Context, path, network string) error {
	if _, err := net.Listen("unix", path); err != nil {
		return err
	}
	if _, err := net.ListenUnix("unix", &net.UnixAddr{Name: path, Net: "unix"}); err != nil {
		return err
	}
	if _, err := net.ListenPacket("unixgram", path); err != nil {
		return err
	}
	if _, err := net.ListenUnixgram("unixgram", &net.UnixAddr{Name: path, Net: "unixgram"}); err != nil {
		return err
	}
	if _, err := net.Listen(network, path); err != nil {
		return err
	}
	var config net.ListenConfig
	_, err := config.Listen(ctx, "unixpacket", path)
	return err
}
