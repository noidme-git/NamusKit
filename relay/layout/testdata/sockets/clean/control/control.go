// Package control listens on Unix sockets, the one package that does.
//
// Level: organism.
package control

import "net"

// listen listens on the control socket at path.
func listen(path string) (*net.UnixListener, error) {
	return net.ListenUnix("unix", &net.UnixAddr{Name: path, Net: "unix"})
}
