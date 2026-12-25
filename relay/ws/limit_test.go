package ws_test

import (
	"bytes"
	"errors"
	"runtime"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// filled is n bytes of b.
func filled(b byte, n int) []byte {
	return bytes.Repeat([]byte{b}, n)
}

func TestAMessageOverTheLimitClosesWith1009BeforeItsPayloadIsRead(t *testing.T) {
	// The limit is the options' 1 KiB. The frame that goes over is sent without its payload: a connection that
	// read the payload before it closed would wait for it for ever.
	tests := []struct {
		name   string
		before []step // frames sent whole first
		over   []byte // the header of the frame that takes the message over the limit
	}{
		{"one frame a byte over", nil, header(true, 0, opBinary, true, 1025)},
		{"one frame as long as a length goes", nil, header(true, 0, opText, true, 1<<63-1)},
		{"a 16-bit length over", nil, header(true, 0, opBinary, true, 65535)},
		{"the last frame takes the message over", []step{sendFrame(false, opText, filled('a', 1000))},
			header(true, 0, opContinuation, true, 25)},
		{"a middle frame takes it over", []step{sendFrame(false, opBinary, filled(1, 1024))},
			header(false, 0, opContinuation, true, 1)},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzServerRead", append(sent(test.before), test.over...))
			conn, client := accepted(t, options())
			read := readAsync(conn)
			client.run(test.before)
			client.raw(test.over)
			client.expectClose(1009)
			client.expectEnd()
			got := <-read
			var closed ws.CloseError
			if !errors.As(got.err, &closed) || closed.Code != ws.MessageTooBig {
				t.Fatalf("read %v, want a close with 1009", got.err)
			}
		})
	}
}

func TestAFrameHoldsWhatArrivesNotWhatItsHeaderClaims(t *testing.T) {
	// A peer claims a frame of 64 MiB under a 64 MiB limit, sends 10 bytes of it and hangs up: the server holds what
	// came, not what was claimed.
	opts := options()
	opts.MaxMessage = 64 << 20
	claim, sentOfIt := header(true, 0, opBinary, true, 64<<20), masked(filled('a', 10))
	testkit.CheckSeeds(t, "FuzzServerRead", append(claim, sentOfIt...))
	conn, client := accepted(t, opts)
	var before, after runtime.MemStats
	runtime.ReadMemStats(&before)
	read := readAsync(conn)
	client.raw(claim)
	client.raw(sentOfIt)
	_ = client.conn.Close()
	got := <-read
	runtime.ReadMemStats(&after)
	if !errors.Is(got.err, ws.ErrLost) {
		t.Fatalf("read %v, want ErrLost", got.err)
	}
	if grown := after.TotalAlloc - before.TotalAlloc; grown >= 1<<20 {
		t.Errorf("reading allocated %d bytes, want under 1 MiB", grown)
	}
}

func TestAMessageAtTheLimitIsRead(t *testing.T) {
	tests := []struct {
		name  string
		steps []step
	}{
		{"in one frame", []step{sendFrame(true, opBinary, filled(1, 1024))}},
		{"in two frames", []step{
			sendFrame(false, opBinary, filled(1, 1000)),
			sendFrame(true, opContinuation, filled(1, 24)),
		}},
		{"with a full ping between, which doesn't count", []step{
			sendFrame(false, opBinary, filled(1, 1000)),
			sendFrame(true, opPing, filled(2, 125)),
			expectFrame(opPong, filled(2, 125)),
			sendFrame(true, opContinuation, filled(1, 24)),
		}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzServerRead", sent(test.steps))
			conn, client := accepted(t, options())
			read := readAsync(conn)
			client.run(test.steps)
			got := <-read
			if got.err != nil || got.kind != ws.Binary || !bytes.Equal(got.data, filled(1, 1024)) {
				t.Errorf("read %v, %d bytes, %v; want 1024 bytes of binary", got.kind, len(got.data), got.err)
			}
		})
	}
}
