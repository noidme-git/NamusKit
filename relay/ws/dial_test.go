package ws_test

import (
	"bufio"
	"bytes"
	"context"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"io"
	"log"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/testkit"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// rfcRandom gives Dial RFC 6455's sample nonce as its key, then the masking key of RFC 6455's examples for each
// frame it sends.
func rfcRandom() io.Reader {
	key := maskKey()
	return io.MultiReader(strings.NewReader("the sample nonce"), bytes.NewReader(bytes.Repeat(key[:], 8)))
}

// goodAnswer is a server's answer to the handshake rfcRandom's key opens.
const goodAnswer = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
	"Sec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\n"

// dialing is what Dial over a pipe gave, and the server at the pipe's other end.
type dialing struct {
	conn    *ws.Conn
	err     error
	server  *peer
	request *http.Request
}

// dialOver runs Dial to ws://[::1]:7777/feed?since=1 over one end of a pipe. The server at the other end reads
// the opening handshake and sends the answer given, then a blank line, for as long as Dial reads it.
func dialOver(t *testing.T, answer string) dialing {
	t.Helper()
	clientEnd, serverEnd := net.Pipe()
	t.Cleanup(func() {
		_ = clientEnd.Close()
		_ = serverEnd.Close()
	})
	opts := ws.DialOptions{Options: options(), Random: rfcRandom(),
		NetDial: func(_ context.Context, network, address string) (net.Conn, error) {
			if network != "tcp" || address != "[::1]:7777" {
				t.Errorf("dialed %s %s, want tcp [::1]:7777", network, address)
			}
			return clientEnd, nil
		}}
	type result struct {
		conn *ws.Conn
		err  error
	}
	dialed := make(chan result, 1)
	go func() {
		conn, err := ws.Dial(t.Context(), "ws://[::1]:7777/feed?since=1", opts)
		if err != nil {
			_ = clientEnd.Close()
		}
		dialed <- result{conn, err}
	}()
	server := &peer{t: t, conn: serverEnd, reader: bufio.NewReader(serverEnd)}
	request, err := http.ReadRequest(server.reader)
	if err != nil {
		t.Fatalf("reading the handshake: %v", err)
	}
	answered := errorAsync(func() error {
		_, err := serverEnd.Write([]byte(answer + "\r\n"))
		return err
	})
	got := <-dialed
	// An answer Dial refused part way meets a closed pipe, which is no news here.
	<-answered
	return dialing{got.conn, got.err, server, request}
}

func TestDialSendsTheOpeningHandshakeAndMasksItsFrames(t *testing.T) {
	dialed := dialOver(t, goodAnswer)
	if dialed.err != nil {
		t.Fatalf("Dial: %v", dialed.err)
	}
	request := dialed.request
	if request.Method != http.MethodGet || request.RequestURI != "/feed?since=1" || request.Host != "[::1]:7777" {
		t.Errorf("request %s %s to %s", request.Method, request.RequestURI, request.Host)
	}
	for header, want := range map[string]string{
		"Upgrade":               "websocket",
		"Connection":            "Upgrade",
		"Sec-WebSocket-Key":     "dGhlIHNhbXBsZSBub25jZQ==",
		"Sec-WebSocket-Version": "13",
		"Origin":                "",
	} {
		if got := request.Header.Get(header); got != want {
			t.Errorf("%s: %q, want %q", header, got, want)
		}
	}
	// RFC 6455, section 5.7: "A single-frame masked text message ... (contains "Hello")".
	written := errorAsync(func() error { return dialed.conn.Write(ws.Text, []byte("Hello")) })
	got := make([]byte, 11)
	if _, err := io.ReadFull(dialed.server.reader, got); err != nil {
		t.Fatal(err)
	}
	if want := []byte{0x81, 0x85, 0x37, 0xfa, 0x21, 0x3d, 0x7f, 0x9f, 0x4d, 0x51, 0x58}; !bytes.Equal(got, want) {
		t.Errorf("wrote % x, want % x", got, want)
	}
	if err := <-written; err != nil {
		t.Fatal(err)
	}
	// And the unmasked one a server sends.
	read := readAsync(dialed.conn)
	dialed.server.raw([]byte{0x81, 0x05, 0x48, 0x65, 0x6c, 0x6c, 0x6f})
	if message := <-read; message.err != nil || message.kind != ws.Text || string(message.data) != "Hello" {
		t.Errorf("read %v %q %v, want Text \"Hello\"", message.kind, message.data, message.err)
	}
}

func TestDialRefusesABadAnswer(t *testing.T) {
	tests := []struct {
		name   string
		answer string
	}{
		{"200 OK", "HTTP/1.1 200 OK\r\nContent-Length: 0\r\n"},
		{"another accept", strings.ReplaceAll(goodAnswer, "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=", "x3JJHMbDL1EzLkh9GBhXDw==")},
		{"no Upgrade", strings.ReplaceAll(goodAnswer, "Upgrade: websocket\r\n", "")},
		{"no upgrade in Connection", strings.ReplaceAll(goodAnswer, "Connection: Upgrade", "Connection: keep-alive")},
		{"an extension no one asked for", goodAnswer + "Sec-WebSocket-Extensions: permessage-deflate\r\n"},
		{"a subprotocol no one asked for", goodAnswer + "Sec-WebSocket-Protocol: chat\r\n"},
		{"an answer over 64 KiB", goodAnswer + "X-Padding: " + strings.Repeat("a", 64<<10) + "\r\n"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			dialed := dialOver(t, test.answer)
			if !errors.Is(dialed.err, ws.ErrBadHandshake) || dialed.conn != nil {
				t.Fatalf("Dial: %v, %v; want ErrBadHandshake", dialed.conn, dialed.err)
			}
		})
	}
}

func TestTheAnswersCapEndsWithTheAnswer(t *testing.T) {
	// The answer comes just under the 64 KiB cap, and the frame after it takes what Dial's reader has read past it.
	dialed := dialOver(t, goodAnswer+"X-Padding: "+strings.Repeat("a", 64800)+"\r\n")
	if dialed.err != nil {
		t.Fatalf("Dial: %v", dialed.err)
	}
	frame := append(header(true, 0, opBinary, false, 1000), filled(1, 1000)...)
	testkit.CheckSeeds(t, "FuzzClientRead", frame)
	read := readAsync(dialed.conn)
	dialed.server.raw(frame)
	if got := <-read; got.err != nil || !bytes.Equal(got.data, filled(1, 1000)) {
		t.Fatalf("read %d bytes, %v; want the 1000 after the answer", len(got.data), got.err)
	}
}

func TestAClientFailsOnAMaskedFrame(t *testing.T) {
	dialed := dialOver(t, goodAnswer)
	if dialed.err != nil {
		t.Fatalf("Dial: %v", dialed.err)
	}
	maskedHello := append(header(true, 0, opText, true, 5), masked([]byte("Hello"))...)
	testkit.CheckSeeds(t, "FuzzClientRead", maskedHello)
	read := readAsync(dialed.conn)
	dialed.server.raw(maskedHello)
	dialed.server.expectClose(1002)
	dialed.server.expectEnd()
	expectCloseError(t, (<-read).err, ws.CloseError{Code: ws.ProtocolError})
}

func TestDialRefusesAURLBeforeDialing(t *testing.T) {
	tests := []struct {
		url  string
		want error
	}{
		{"ws://192.0.2.1/", ws.ErrCleartext},
		{"ws://relay.example/", ws.ErrCleartext},
		{"ws://localhost:7777/", ws.ErrCleartext},
		{"ws://[2001:db8::1]:7777/", ws.ErrCleartext},
		{"http://[::1]/", ws.ErrBadURL},
		{"https://relay.example/", ws.ErrBadURL},
		{"ws://user:secret@[::1]/", ws.ErrBadURL},
		{"wss://user:secret@relay.example/", ws.ErrBadURL},
		{"ws://[::1]/#part", ws.ErrBadURL},
		{"ws:///feed", ws.ErrBadURL},
		{"not a url at all\x7f", ws.ErrBadURL},
	}
	for _, test := range tests {
		t.Run(test.url, func(t *testing.T) {
			opts := ws.DialOptions{Options: options(), NetDial: func(_ context.Context, _, address string) (net.Conn, error) {
				t.Errorf("dialed %s", address)
				return nil, errors.New("no network in this test")
			}}
			conn, err := ws.Dial(t.Context(), test.url, opts)
			if !errors.Is(err, test.want) || conn != nil {
				t.Fatalf("Dial: %v, %v; want %v", conn, err, test.want)
			}
			if strings.Contains(err.Error(), "secret") {
				t.Errorf("the refusal repeats the URL's user info: %v", err)
			}
		})
	}
}

// echoServer is a server on loopback that accepts WebSockets and sends each message back, until the client closes.
func echoServer(t *testing.T, secure bool) *httptest.Server {
	t.Helper()
	server := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		conn, err := ws.Accept(w, r, options())
		if err != nil {
			return
		}
		for {
			kind, data, err := conn.Read()
			if err != nil || conn.Write(kind, data) != nil {
				return
			}
		}
	}))
	// A client that refuses the server's certificate is a case below, not news.
	server.Config.ErrorLog = log.New(io.Discard, "", 0)
	if secure {
		server.StartTLS()
	} else {
		server.Start()
	}
	t.Cleanup(server.Close)
	return server
}

// expectEcho writes a message and reads it back.
func expectEcho(t *testing.T, conn *ws.Conn) {
	t.Helper()
	if err := conn.Write(ws.Text, []byte("there and back")); err != nil {
		t.Fatal(err)
	}
	kind, data, err := conn.Read()
	if err != nil || kind != ws.Text || string(data) != "there and back" {
		t.Fatalf("read %v %q %v, want the message back", kind, data, err)
	}
	if err := conn.Close(ws.NormalClosure, "", inFive()); err != nil {
		t.Fatalf("Close: %v", err)
	}
}

func TestDialTalksToAServerOnLoopback(t *testing.T) {
	// The test server listens on IPv4's loopback address.
	server := echoServer(t, false)
	conn, err := ws.Dial(t.Context(), "ws://"+server.Listener.Addr().String()+"/", ws.DialOptions{Options: options()})
	if err != nil {
		t.Fatalf("Dial: %v", err)
	}
	expectEcho(t, conn)
}

func TestDialSpeaksTLSForWSS(t *testing.T) {
	server := echoServer(t, true)
	roots := x509.NewCertPool()
	roots.AddCert(server.Certificate())
	url := "wss://" + server.Listener.Addr().String() + "/"
	conn, err := ws.Dial(t.Context(), url, ws.DialOptions{Options: options(), TLS: &tls.Config{RootCAs: roots}})
	if err != nil {
		t.Fatalf("Dial: %v", err)
	}
	expectEcho(t, conn)

	// Without the server's root, the certificate is refused.
	var unknown x509.UnknownAuthorityError
	noRoots := &tls.Config{RootCAs: x509.NewCertPool()}
	if conn, err := ws.Dial(t.Context(), url, ws.DialOptions{Options: options(), TLS: noRoots}); !errors.As(err, &unknown) {
		t.Fatalf("Dial without the root: %v, %v; want the certificate refused", conn, err)
	}
}
