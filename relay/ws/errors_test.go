package ws_test

import (
	"context"
	"errors"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"syscall"
	"testing"

	"github.com/noidme-git/NamusKit/relay/ws"
)

// lostToAReset is what a server's Read returns when its client, over a loopback TCP pair, resets the connection,
// and the addresses of both ends.
func lostToAReset(t *testing.T) (error, []string) {
	read := make(chan error, 1)
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		conn, err := ws.Accept(w, r, options())
		if err == nil {
			_, _, err = conn.Read()
		}
		read <- err
	}))
	t.Cleanup(server.Close)
	var client *net.TCPConn
	netDial := func(ctx context.Context, network, address string) (net.Conn, error) {
		conn, err := (&net.Dialer{}).DialContext(ctx, network, address)
		if err == nil {
			client = conn.(*net.TCPConn)
		}
		return conn, err
	}
	opts := ws.DialOptions{Options: options(), NetDial: netDial}
	if _, err := ws.Dial(t.Context(), "ws://"+server.Listener.Addr().String()+"/", opts); err != nil {
		t.Fatalf("Dial: %v", err)
	}
	host, _, err := net.SplitHostPort(server.Listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	addresses := []string{server.Listener.Addr().String(), client.LocalAddr().String(), host}
	// Closing with no linger resets the connection: no close frame, no FIN.
	if err := client.SetLinger(0); err != nil {
		t.Fatal(err)
	}
	_ = client.Close()
	return <-read, addresses
}

// resetWrites is a network connection whose writes fail as a TCP connection's do once its peer has reset it,
// naming both ends.
type resetWrites struct {
	net.Conn
}

// The addresses resetWrites names.
var (
	resetServer = &net.TCPAddr{IP: net.IPv4(192, 0, 2, 10), Port: 443}
	resetClient = &net.TCPAddr{IP: net.IPv4(198, 51, 100, 7), Port: 51234}
)

func (resetWrites) Write([]byte) (int, error) {
	return 0, &net.OpError{Op: "write", Net: "tcp", Source: resetServer, Addr: resetClient,
		Err: os.NewSyscallError("write", syscall.ECONNRESET)}
}

// acceptAnsweringAReset is what Accept returns when its answer meets a reset, and the addresses the network's error
// names.
func acceptAnsweringAReset(t *testing.T) (error, []string) {
	serverEnd, peerEnd := net.Pipe()
	t.Cleanup(func() {
		_ = serverEnd.Close()
		_ = peerEnd.Close()
	})
	writer := &hijackWriter{header: http.Header{}, conn: resetWrites{serverEnd}}
	conn, err := ws.Accept(writer, upgradeRequest("dGhlIHNhbXBsZSBub25jZQ=="), options())
	if conn != nil {
		t.Errorf("Accept gave a connection whose answer wasn't sent")
	}
	return err, []string{resetServer.String(), resetClient.String(), "192.0.2.10", "198.51.100.7"}
}

func TestANetworkErrorNamesNoAddress(t *testing.T) {
	// A server that logs these errors must not write its clients' addresses to its log, so the network's error
	// reaches the caller whole, for errors.Is and errors.As, but its text leaves the addresses out.
	tests := []struct {
		name   string
		failed func(t *testing.T) (error, []string)
		want   error
	}{
		{"Read, when the client resets the connection", lostToAReset, ws.ErrLost},
		{"Accept, when its answer meets a reset", acceptAnsweringAReset, nil},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			err, addresses := test.failed(t)
			if !errors.Is(err, syscall.ECONNRESET) || test.want != nil && !errors.Is(err, test.want) {
				t.Fatalf("failed with %v, want a reset", err)
			}
			if op := (*net.OpError)(nil); !errors.As(err, &op) {
				t.Errorf("failed with %v, want the network's own error inside", err)
			}
			if !strings.Contains(err.Error(), "connection reset by peer") {
				t.Errorf("failed with %q, want what went wrong", err)
			}
			for _, address := range addresses {
				if strings.Contains(err.Error(), address) {
					t.Errorf("failed with %q, which names %s", err, address)
				}
			}
		})
	}
}
