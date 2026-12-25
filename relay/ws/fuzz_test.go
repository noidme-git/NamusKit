package ws_test

import (
	"bytes"
	"context"
	"errors"
	"io"
	"net"
	"net/http"
	"runtime"
	"testing"
	"time"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// streamConn is a network connection that reads the bytes it was given and then ends, as a peer that sent them and
// hung up does. What is written to it is dropped, and its close and deadlines do nothing.
type streamConn struct {
	stream *bytes.Reader
}

func (c streamConn) Read(b []byte) (int, error)     { return c.stream.Read(b) }
func (streamConn) Write(b []byte) (int, error)      { return len(b), nil }
func (streamConn) Close() error                     { return nil }
func (streamConn) LocalAddr() net.Addr              { return &net.TCPAddr{} }
func (streamConn) RemoteAddr() net.Addr             { return &net.TCPAddr{} }
func (streamConn) SetDeadline(time.Time) error      { return nil }
func (streamConn) SetReadDeadline(time.Time) error  { return nil }
func (streamConn) SetWriteDeadline(time.Time) error { return nil }

// fuzzLimits are the message limits each fuzz test reads its input under: the tests' 1 KiB, which a message goes
// over with few bytes, and 64 MiB, which a frame's header can claim when few of its bytes come.
func fuzzLimits() []int64 {
	return []int64{1 << 10, 64 << 20}
}

// FuzzServerRead gives a server's connection any bytes as the frames a client sends, under each of fuzzLimits, and
// holds it to what Read promises (readAll). Its seeds hold every client's frames a unit table sends.
func FuzzServerRead(f *testing.F) {
	// Beside the unit tables' frames: a message of empty frames, a close with a reason, and a message as long as a
	// 16-bit length goes, claimed and cut short.
	testkit.CheckSeeds(f, f.Name(),
		append(append(sendFrame(false, opText, nil).send, sendFrame(false, opContinuation, nil).send...),
			sendFrame(true, opContinuation, nil).send...),
		sendFrame(true, opClose, closePayload(4999, "€")).send,
		append(header(true, 0, opBinary, true, 65535), masked(filled(1, 100))...),
	)
	f.Fuzz(func(t *testing.T, input []byte) {
		for _, limit := range fuzzLimits() {
			opts := options()
			opts.MaxMessage = limit
			conn, err := ws.Accept(&hijackWriter{header: http.Header{}, conn: streamConn{bytes.NewReader(input)}},
				upgradeRequest("dGhlIHNhbXBsZSBub25jZQ=="), opts)
			if err != nil {
				t.Fatalf("Accept: %v", err)
			}
			readAll(t, conn, limit, len(input))
		}
	})
}

// FuzzClientRead gives a client's connection any bytes as the frames a server sends after its answer to the
// opening handshake, under each of fuzzLimits, and holds it to what Read promises (readAll). Its seeds hold every
// server's frames a unit table sends.
func FuzzClientRead(f *testing.F) {
	// Beside the unit tables' frames: RFC 6455's unmasked Hello (section 5.7), the same split in two with a ping
	// between, a close, and a frame claiming 64 MiB that sends 10 bytes.
	testkit.CheckSeeds(f, f.Name(),
		[]byte{0x81, 0x05, 0x48, 0x65, 0x6c, 0x6c, 0x6f},
		[]byte{0x01, 0x03, 0x48, 0x65, 0x6c, 0x89, 0x00, 0x80, 0x02, 0x6c, 0x6f},
		append(header(true, 0, opClose, false, 2), closePayload(1000, "")...),
		append(header(true, 0, opBinary, false, 64<<20), filled('a', 10)...),
	)
	f.Fuzz(func(t *testing.T, input []byte) {
		for _, limit := range fuzzLimits() {
			opts := ws.DialOptions{Options: options(), Random: endlessRandom(),
				NetDial: func(context.Context, string, string) (net.Conn, error) {
					return streamConn{bytes.NewReader(append([]byte(goodAnswer+"\r\n"), input...))}, nil
				}}
			opts.MaxMessage = limit
			conn, err := ws.Dial(t.Context(), "ws://[::1]:7777/", opts)
			if err != nil {
				t.Fatalf("Dial: %v", err)
			}
			readAll(t, conn, limit, len(input))
		}
	})
}

// endlessRandom gives Dial RFC 6455's sample nonce as its key, as rfcRandom does, and then the masking key of RFC
// 6455's examples for every frame it sends, however many.
func endlessRandom() io.Reader {
	key := maskKey()
	return io.MultiReader(bytes.NewReader([]byte("the sample nonce")), repeated(key[:]))
}

// repeated is a reader of pattern, over and over.
func repeated(pattern []byte) io.Reader {
	return &repeater{pattern: pattern}
}

// repeater reads its pattern, over and over, from where its last read stopped.
type repeater struct {
	pattern []byte
	at      int
}

func (r *repeater) Read(b []byte) (int, error) {
	for index := range b {
		b[index] = r.pattern[r.at]
		r.at = (r.at + 1) % len(r.pattern)
	}
	return len(b), nil
}

// readAll reads conn's messages, from a peer that sent sent bytes and hung up, until Read fails, and holds each read
// to what Read promises: a message is text or binary, of at most limit bytes and held in at most limit, and text is
// UTF-8; once Read fails, it fails again with the same error; and the reading allocates no more than the bytes that
// came allow, however long a frame its header claims: at most four times as many, and two payload chunks of 16 KiB,
// with room for the connection and the runtime's own.
func readAll(t *testing.T, conn *ws.Conn, limit int64, sent int) {
	t.Helper()
	const room = 256 << 10
	var before, after runtime.MemStats
	runtime.ReadMemStats(&before)
	for {
		kind, data, err := conn.Read()
		if err != nil {
			if _, _, again := conn.Read(); !errors.Is(again, err) {
				t.Errorf("read %v, then %v", err, again)
			}
			break
		}
		if kind != ws.Text && kind != ws.Binary || int64(len(data)) > limit || int64(cap(data)) > limit ||
			kind == ws.Text && !utf8.Valid(data) {
			t.Errorf("read a message of kind %v, %d bytes held in %d, under a limit of %d", kind, len(data),
				cap(data), limit)
		}
	}
	runtime.ReadMemStats(&after)
	if grown := after.TotalAlloc - before.TotalAlloc; grown > uint64(4*sent+2*16<<10+room) {
		t.Errorf("reading %d bytes under a limit of %d allocated %d bytes", sent, limit, grown)
	}
}
