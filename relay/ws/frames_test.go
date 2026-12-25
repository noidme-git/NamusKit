package ws_test

import (
	"bytes"
	"errors"
	"io"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// step is one thing a peer does in a scripted exchange: sends a frame, or reads one and checks it.
type step struct {
	send   []byte // the bytes the peer writes, when it sends
	expect *frame // the frame the peer reads, when it reads
}

// sendFrame is a step that sends one masked frame, as a client does.
func sendFrame(fin bool, opcode byte, payload []byte) step {
	return step{send: append(header(fin, 0, opcode, true, uint64(len(payload))), masked(payload)...)}
}

// expectFrame is a step that reads one frame from a server: unmasked, final.
func expectFrame(opcode byte, payload []byte) step {
	return step{expect: &frame{fin: true, opcode: opcode, payload: payload}}
}

// sent is the bytes the steps send, in order: a scripted exchange as a fuzz test's seed holds it.
func sent(steps []step) []byte {
	var out []byte
	for _, s := range steps {
		out = append(out, s.send...)
	}
	return out
}

// run plays the steps from the peer's side.
func (p *peer) run(steps []step) {
	p.t.Helper()
	for _, s := range steps {
		if s.expect == nil {
			p.raw(s.send)
			continue
		}
		got := p.read()
		if got.fin != s.expect.fin || got.rsv != 0 || got.opcode != s.expect.opcode || got.masked ||
			!bytes.Equal(got.payload, s.expect.payload) {
			p.t.Errorf("read %+v, want %+v", got, *s.expect)
		}
	}
}

// message is what Read returned.
type message struct {
	kind ws.Kind
	data []byte
	err  error
}

// readAsync reads one message on its own goroutine, as a server's read loop does while the peer writes.
func readAsync(conn *ws.Conn) <-chan message {
	done := make(chan message, 1)
	go func() {
		kind, data, err := conn.Read()
		done <- message{kind, data, err}
	}()
	return done
}

func TestServerReadsRFC6455sMaskedHello(t *testing.T) {
	// RFC 6455, section 5.7: "A single-frame masked text message ... (contains "Hello")".
	hello := []byte{0x81, 0x85, 0x37, 0xfa, 0x21, 0x3d, 0x7f, 0x9f, 0x4d, 0x51, 0x58}
	testkit.CheckSeeds(t, "FuzzServerRead", hello)
	conn, client := accepted(t, options())
	read := readAsync(conn)
	client.raw(hello)
	got := <-read
	if got.err != nil || got.kind != ws.Text || string(got.data) != "Hello" {
		t.Fatalf("read %v %q %v, want Text \"Hello\"", got.kind, got.data, got.err)
	}
}

func TestServerWritesUnmaskedFrames(t *testing.T) {
	// RFC 6455, section 5.7: the unmasked frames a server sends.
	tests := []struct {
		name string
		kind ws.Kind
		data []byte
		want []byte
	}{
		{"a text Hello", ws.Text, []byte("Hello"), []byte{0x81, 0x05, 0x48, 0x65, 0x6c, 0x6c, 0x6f}},
		{"256 bytes of binary", ws.Binary, bytes.Repeat([]byte{7}, 256),
			append([]byte{0x82, 0x7E, 0x01, 0x00}, bytes.Repeat([]byte{7}, 256)...)},
		{"64 KiB of binary", ws.Binary, bytes.Repeat([]byte{9}, 65536),
			append([]byte{0x82, 0x7F, 0, 0, 0, 0, 0, 1, 0, 0}, bytes.Repeat([]byte{9}, 65536)...)},
		{"an empty text", ws.Text, nil, []byte{0x81, 0x00}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			conn, client := accepted(t, options())
			written := make(chan error, 1)
			go func() { written <- conn.Write(test.kind, test.data) }()
			got := make([]byte, len(test.want))
			if _, err := io.ReadFull(client.reader, got); err != nil {
				t.Fatal(err)
			}
			if err := <-written; err != nil {
				t.Fatal(err)
			}
			if !bytes.Equal(got, test.want) {
				t.Errorf("wrote % x, want % x", got[:min(len(got), 16)], test.want[:min(len(test.want), 16)])
			}
		})
	}
}

func TestWriteRefusesWhatNoFrameMayCarry(t *testing.T) {
	tests := []struct {
		name string
		kind ws.Kind
		data []byte
	}{
		{"text that isn't UTF-8", ws.Text, []byte{0xff}},
		{"a kind that isn't text or binary", ws.Kind(9), []byte("x")},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			conn, _ := accepted(t, options())
			// Nothing reads the pipe, so a frame written would block here.
			if err := conn.Write(test.kind, test.data); err == nil {
				t.Fatal("written")
			}
		})
	}
}

func TestServerJoinsFragments(t *testing.T) {
	euro := []byte("€") // three bytes, split across the frames below
	tests := []struct {
		name  string
		steps []step
		kind  ws.Kind
		want  []byte
	}{
		{"text in two frames", []step{
			sendFrame(false, opText, []byte("Hel")),
			sendFrame(true, opContinuation, []byte("lo")),
		}, ws.Text, []byte("Hello")},
		{"binary in three frames", []step{
			sendFrame(false, opBinary, []byte{1}),
			sendFrame(false, opContinuation, []byte{2, 3}),
			sendFrame(true, opContinuation, []byte{4}),
		}, ws.Binary, []byte{1, 2, 3, 4}},
		{"a character split across frames", []step{
			sendFrame(false, opText, euro[:2]),
			sendFrame(true, opContinuation, euro[2:]),
		}, ws.Text, euro},
		{"a ping between the frames, answered at once", []step{
			sendFrame(false, opText, []byte("Hel")),
			sendFrame(true, opPing, []byte("are you there")),
			expectFrame(opPong, []byte("are you there")),
			sendFrame(true, opContinuation, []byte("lo")),
		}, ws.Text, []byte("Hello")},
		{"an empty frame first", []step{
			sendFrame(false, opBinary, nil),
			sendFrame(true, opContinuation, []byte{5}),
		}, ws.Binary, []byte{5}},
		{"an unasked pong between the frames, ignored", []step{
			sendFrame(false, opText, []byte("a")),
			sendFrame(true, opPong, []byte("unasked")),
			sendFrame(true, opContinuation, []byte("b")),
		}, ws.Text, []byte("ab")},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzServerRead", sent(test.steps))
			conn, client := accepted(t, options())
			read := readAsync(conn)
			client.run(test.steps)
			got := <-read
			if got.err != nil || got.kind != test.kind || !bytes.Equal(got.data, test.want) {
				t.Errorf("read %v %q %v, want %v %q", got.kind, got.data, got.err, test.kind, test.want)
			}
		})
	}
}

func TestServerFailsOnAFrameRFC6455Refuses(t *testing.T) {
	const protocolError, invalidData = 1002, 1007
	frameWith := func(fin bool, rsv, opcode byte, isMasked bool, payload []byte) []byte {
		out := header(fin, rsv, opcode, isMasked, uint64(len(payload)))
		if isMasked {
			return append(out, masked(payload)...)
		}
		return append(out, payload...)
	}
	tests := []struct {
		name  string
		sends [][]byte
		code  uint16
	}{
		{"an unmasked frame from a client", [][]byte{frameWith(true, 0, opText, false, []byte("Hello"))},
			protocolError},
		{"a reserved bit set", [][]byte{frameWith(true, 0x4, opText, true, []byte("x"))}, protocolError},
		{"an unknown data opcode", [][]byte{frameWith(true, 0, 0x3, true, []byte("x"))}, protocolError},
		{"an unknown control opcode", [][]byte{frameWith(true, 0, 0xB, true, nil)}, protocolError},
		{"a continuation with nothing to continue", [][]byte{frameWith(true, 0, opContinuation, true,
			[]byte("x"))}, protocolError},
		{"a new message inside a fragmented one", [][]byte{
			frameWith(false, 0, opText, true, []byte("a")),
			frameWith(true, 0, opText, true, []byte("b")),
		}, protocolError},
		{"a fragmented ping", [][]byte{frameWith(false, 0, opPing, true, nil)}, protocolError},
		{"a ping of 126 bytes", [][]byte{frameWith(true, 0, opPing, true, make([]byte, 126))}, protocolError},
		{"a length with its top bit set", [][]byte{{0x82, 0xFF, 0x80, 0, 0, 0, 0, 0, 0, 1, 0x37, 0xfa, 0x21, 0x3d}},
			protocolError},
		{"text that isn't UTF-8", [][]byte{frameWith(true, 0, opText, true, []byte{0xff})}, invalidData},
		{"text that stops being UTF-8 in its last frame", [][]byte{
			frameWith(false, 0, opText, true, []byte{0xe2, 0x82}),
			frameWith(true, 0, opContinuation, true, []byte{0x28}),
		}, invalidData},
		{"a close of one byte", [][]byte{frameWith(true, 0, opClose, true, []byte{3})}, protocolError},
		{"a close with 1005, which no frame carries", [][]byte{frameWith(true, 0, opClose, true,
			closePayload(1005, ""))}, protocolError},
		{"a close with 999", [][]byte{frameWith(true, 0, opClose, true, closePayload(999, ""))}, protocolError},
		{"a close with 2000", [][]byte{frameWith(true, 0, opClose, true, closePayload(2000, ""))}, protocolError},
		{"a close whose reason isn't UTF-8", [][]byte{frameWith(true, 0, opClose, true,
			closePayload(1000, "\xff"))}, invalidData},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			testkit.CheckSeeds(t, "FuzzServerRead", bytes.Join(test.sends, nil))
			conn, client := accepted(t, options())
			read := readAsync(conn)
			for _, send := range test.sends {
				client.raw(send)
			}
			client.expectClose(test.code)
			client.expectEnd()
			got := <-read
			var closed ws.CloseError
			if !errors.As(got.err, &closed) || closed.Code != ws.Code(test.code) {
				t.Fatalf("read %v, want a close with %d", got.err, test.code)
			}
			if _, _, again := conn.Read(); !errors.Is(again, got.err) {
				t.Errorf("read again %v, want %v", again, got.err)
			}
		})
	}
}
