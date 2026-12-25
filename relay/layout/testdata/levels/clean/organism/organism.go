// Package organism is a fixture organism: it owns files, sockets and the clock.
//
// Level: organism.
package organism

import (
	"log"
	"net"
	"os"
	"time"

	"example.com/fixture/molecule"
)

// Run reads the clock and the network.
func Run() {
	_ = molecule.Next(time.Now)
	_, _ = net.Dial("tcp", "localhost:1")
	_, _ = os.ReadFile("fixture")
	log.Print("fixture")
}
