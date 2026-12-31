package ws_test

import (
	"bufio"
	"encoding/binary"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// start is the time the tests' clocks start at.
func start() time.Time {
	return time.Date(2026, 12, 23, 9, 0, 0, 0, time.UTC)
}

// options are the options the tests accept and dial with: a message limit of 1 KiB and a clock moved by hand.
func options() ws.Options {
	return ws.Options{MaxMessage: 1024, Clock: testkit.NewManualClock(start())}
}

// upgradeRequest is a client's opening handshake as RFC 6455 gives it, with the key given.
func upgradeRequest(key string) *http.Request {
	request := httptest.NewRequest(http.MethodGet, "http://relay.example/", nil)
	request.Header.Set("Upgrade", "websocket")
	request.Header.Set("Connection", "Upgrade")
	request.Header.Set("Sec-WebSocket-Key", key)
	request.Header.Set("Sec-WebSocket-Version", "13")
	return request
}

// hijackWriter is a ResponseWriter whose connection is one end of a pipe, handed over as an HTTP server hands over
// its connection to a handler that hijacks it.
type hijackWriter struct {
	header http.Header
	conn   net.Conn
}

func (w *hijackWriter) Header() http.Header         { return w.header }
func (w *hijackWriter) Write(b []byte) (int, error) { return len(b), nil }
func (w *hijackWriter) WriteHeader(int)             {}

func (w *hijackWriter) Hijack() (net.Conn, *bufio.ReadWriter, error) {
	return w.conn, bufio.NewReadWriter(bufio.NewReader(w.conn), bufio.NewWriter(w.conn)), nil
}

// frame is one WebSocket frame as a peer reads it off the wire, its payload unmasked.
type frame struct {
	fin     bool
	rsv     byte
	opcode  byte
	masked  bool
	payload []byte
}

// The opcodes, as RFC 6455 section 5.2 numbers them.
const (
	opContinuation = 0x0
	opText         = 0x1
	opBinary       = 0x2
	opClose        = 0x8
	opPing         = 0x9
	opPong         = 0xA
)

// maskKey is the masking key of RFC 6455's examples in section 5.7.
func maskKey() [4]byte {
	return [4]byte{0x37, 0xfa, 0x21, 0x3d}
}

// peer is the other end of a connection under test, reading and writing frames byte by byte as RFC 6455 lays them
// out, with nothing of the package under test.
type peer struct {
	t        *testing.T
	conn     net.Conn
	reader   *bufio.Reader
	masks    bool           // whether the frames it sends are masked, as a client's are
	response *http.Response // the server's answer to the opening handshake, for a peer that is a client
	sent     []byte         // the bytes of the frames it has sent
}

// newPeer makes the peer at an end of a pipe, whose other end is the connection under test: a client, which masks its
// frames, or a server. As the test ends, the seeds of the fuzz test that reads such a peer's frames, FuzzServerRead a
// client's and FuzzClientRead a server's, must hold all it sent (testkit.CheckSeeds), so those two replay every frame a
// unit test sends.
func newPeer(t *testing.T, conn net.Conn, isClient bool) *peer {
	p := &peer{t: t, conn: conn, reader: bufio.NewReader(conn), masks: isClient}
	fuzz := "FuzzClientRead"
	if isClient {
		fuzz = "FuzzServerRead"
	}
	t.Cleanup(func() {
		if len(p.sent) > 0 {
			testkit.CheckSeeds(t, fuzz, p.sent)
		}
	})
	return p
}

// acceptOver runs Accept on one end of a pipe for the request, and returns the connection and the peer at the
// other end, which has read the server's answer. It fails the test when Accept fails.
func acceptOver(t *testing.T, request *http.Request, opts ws.Options) (*ws.Conn, *peer) {
	t.Helper()
	serverEnd, peerEnd := net.Pipe()
	t.Cleanup(func() {
		_ = serverEnd.Close()
		_ = peerEnd.Close()
	})
	type result struct {
		conn *ws.Conn
		err  error
	}
	accepted := make(chan result, 1)
	go func() {
		conn, err := ws.Accept(&hijackWriter{header: http.Header{}, conn: serverEnd}, request, opts)
		if err != nil {
			_ = serverEnd.Close()
		}
		accepted <- result{conn, err}
	}()
	p := newPeer(t, peerEnd, true)
	response, readErr := http.ReadResponse(p.reader, request)
	got := <-accepted
	if got.err != nil {
		t.Fatalf("Accept: %v", got.err)
	}
	if readErr != nil {
		t.Fatalf("reading the answer: %v", readErr)
	}
	p.response = response
	return got.conn, p
}

// accepted is a server connection over a pipe, with a message limit of 1 KiB, and its client peer.
func accepted(t *testing.T, opts ws.Options) (*ws.Conn, *peer) {
	t.Helper()
	return acceptOver(t, upgradeRequest("dGhlIHNhbXBsZSBub25jZQ=="), opts)
}

// header is a frame's header with the length and masking key given.
func header(fin bool, rsv, opcode byte, masked bool, length uint64) []byte {
	first := rsv<<4 | opcode
	if fin {
		first |= 0x80
	}
	var maskBit byte
	if masked {
		maskBit = 0x80
	}
	out := []byte{first}
	switch {
	case length < 126:
		out = append(out, maskBit|byte(length))
	case length < 1<<16:
		out = append(out, maskBit|126)
		out = binary.BigEndian.AppendUint16(out, uint16(length))
	default:
		out = append(out, maskBit|127)
		out = binary.BigEndian.AppendUint64(out, length)
	}
	if masked {
		key := maskKey()
		out = append(out, key[:]...)
	}
	return out
}

// masked is the payload masked with maskKey.
func masked(payload []byte) []byte {
	key := maskKey()
	out := make([]byte, len(payload))
	for index, b := range payload {
		out[index] = b ^ key[index%4]
	}
	return out
}

// raw writes bytes as they are.
func (p *peer) raw(b []byte) {
	p.t.Helper()
	p.sent = append(p.sent, b...)
	if _, err := p.conn.Write(b); err != nil {
		p.t.Fatalf("peer writing: %v", err)
	}
}

// send writes one frame, masked if the peer masks.
func (p *peer) send(fin bool, opcode byte, payload []byte) {
	p.t.Helper()
	frame := header(fin, 0, opcode, p.masks, uint64(len(payload)))
	if p.masks {
		frame = append(frame, masked(payload)...)
	} else {
		frame = append(frame, payload...)
	}
	p.raw(frame)
}

// closePayload is a close frame's payload: the code, then the reason.
func closePayload(code uint16, reason string) []byte {
	return append(binary.BigEndian.AppendUint16(nil, code), reason...)
}

// read reads one frame, failing the test when the connection ends first.
func (p *peer) read() frame {
	p.t.Helper()
	got, err := p.next()
	if err != nil {
		p.t.Fatalf("peer reading: %v", err)
	}
	return got
}

// next reads one frame.
func (p *peer) next() (frame, error) {
	var head [2]byte
	if _, err := io.ReadFull(p.reader, head[:]); err != nil {
		return frame{}, err
	}
	got := frame{fin: head[0]&0x80 != 0, rsv: head[0] >> 4 & 0x7, opcode: head[0] & 0xF, masked: head[1]&0x80 != 0}
	length := uint64(head[1] & 0x7F)
	switch length {
	case 126:
		var extended [2]byte
		if _, err := io.ReadFull(p.reader, extended[:]); err != nil {
			return frame{}, err
		}
		length = uint64(binary.BigEndian.Uint16(extended[:]))
	case 127:
		var extended [8]byte
		if _, err := io.ReadFull(p.reader, extended[:]); err != nil {
			return frame{}, err
		}
		length = binary.BigEndian.Uint64(extended[:])
	}
	var key [4]byte
	if got.masked {
		if _, err := io.ReadFull(p.reader, key[:]); err != nil {
			return frame{}, err
		}
	}
	got.payload = make([]byte, length)
	if _, err := io.ReadFull(p.reader, got.payload); err != nil {
		return frame{}, err
	}
	if got.masked {
		for index := range got.payload {
			got.payload[index] ^= key[index%4]
		}
	}
	return got, nil
}

// expectClose reads a close frame with the code given, and checks that its sender masks it as its role says.
func (p *peer) expectClose(code uint16) frame {
	p.t.Helper()
	got := p.read()
	if got.opcode != opClose || len(got.payload) < 2 {
		p.t.Fatalf("read opcode %#x with %d bytes, want a close with code %d", got.opcode, len(got.payload), code)
	}
	if at := binary.BigEndian.Uint16(got.payload); at != code {
		p.t.Fatalf("close code %d, want %d", at, code)
	}
	if got.masked == p.masks {
		p.t.Errorf("the close is masked %v, sent to a peer that masks %v", got.masked, p.masks)
	}
	return got
}

// expectEnd reads the end of the connection: the other side has dropped it.
func (p *peer) expectEnd() {
	p.t.Helper()
	got, err := p.next()
	if err == nil {
		p.t.Fatalf("read opcode %#x, want the connection dropped", got.opcode)
	}
	if !errors.Is(err, io.EOF) && !errors.Is(err, io.ErrClosedPipe) {
		p.t.Fatalf("read %v, want the connection dropped", err)
	}
}
