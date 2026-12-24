package ws

import (
	"bufio"
	"cmp"
	"context"
	"crypto/rand"
	"crypto/tls"
	"encoding/base64"
	"fmt"
	"io"
	"math"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"strings"
)

// maxAnswer is the most a server's answer to the opening handshake, its status line and headers, may take: nothing in
// http.ReadResponse bounds them.
const maxAnswer = 64 << 10

// DialOptions are what Dial needs beyond a connection's Options.
type DialOptions struct {
	Options
	// TLS configures a wss:// connection. Nil means the system's roots; an empty ServerName means the URL's host.
	// Dial takes nothing below TLS 1.2, whatever MinVersion says.
	TLS *tls.Config
	// Random gives the handshake's key and the masking keys of the frames the client sends. Nil means crypto/rand.
	Random io.Reader
	// NetDial opens the network connection to a host and port. Nil means a net.Dialer's.
	NetDial func(ctx context.Context, network, address string) (net.Conn, error)
}

// Dial opens a WebSocket connection to a ws:// or wss:// URL, as a client. ws:// is cleartext, so Dial takes it only
// to a loopback address written as one (IPv4's 127/8, or [::1]), never to a name, and refuses anything else with
// ErrCleartext; wss:// goes through crypto/tls to any host, checked against TLS's roots. A URL of another scheme, or
// with user info or a fragment, is refused with ErrBadURL. Both refusals come before anything is dialed, and never
// repeat the URL. The context bounds the dialing and the opening handshake, and has no part in the connection once
// Dial returns. Dial offers no subprotocol or extension, and refuses an answer that names one with ErrBadHandshake,
// as it refuses any answer RFC 6455 doesn't allow, and one whose status line and headers run over 64 KiB.
func Dial(ctx context.Context, rawURL string, opts DialOptions) (*Conn, error) {
	connOpts, err := opts.Options.withDefaults()
	if err != nil {
		return nil, err
	}
	to, err := parseTarget(rawURL)
	if err != nil {
		return nil, err
	}
	random, netDial := opts.Random, opts.NetDial
	if random == nil {
		random = rand.Reader
	}
	if netDial == nil {
		netDial = (&net.Dialer{}).DialContext
	}
	netConn, err := netDial(ctx, "tcp", to.address)
	if err != nil {
		return nil, fmt.Errorf("ws: dialing: %w", err)
	}
	// When the context ends before the handshake does, the network connection closes under it.
	watching := context.AfterFunc(ctx, func() { _ = netConn.Close() })
	conn, err := open(ctx, netConn, to, opts.TLS, random, connOpts)
	if !watching() && err == nil {
		err = fmt.Errorf("ws: the handshake: %w", context.Cause(ctx))
	}
	if err != nil {
		_ = netConn.Close()
		return nil, err
	}
	return conn, nil
}

// target is where a URL sends Dial.
type target struct {
	secure  bool   // wss://
	host    string // the host, without brackets
	address string // the host and port to dial
	hostTag string // the Host header: the host, and the port if the URL gives one
	path    string // the path and query to ask for
}

// parseTarget reads a URL Dial may take, or refuses it.
func parseTarget(rawURL string) (target, error) {
	parsed, err := url.Parse(rawURL)
	if err != nil {
		return target{}, fmt.Errorf("%w: it doesn't parse", ErrBadURL)
	}
	to := target{host: parsed.Hostname(), hostTag: parsed.Host, path: parsed.RequestURI()}
	port := parsed.Port()
	switch parsed.Scheme {
	case "ws":
		port = cmp.Or(port, "80")
	case "wss":
		to.secure, port = true, cmp.Or(port, "443")
	default:
		return target{}, fmt.Errorf("%w: a scheme other than ws or wss", ErrBadURL)
	}
	switch {
	case parsed.User != nil:
		return target{}, fmt.Errorf("%w: user info", ErrBadURL)
	case strings.ContainsRune(rawURL, '#'):
		return target{}, fmt.Errorf("%w: a fragment", ErrBadURL)
	case to.host == "" || parsed.Opaque != "":
		return target{}, fmt.Errorf("%w: no host", ErrBadURL)
	}
	if !to.secure {
		if address, err := netip.ParseAddr(to.host); err != nil || !address.IsLoopback() {
			return target{}, ErrCleartext
		}
	}
	to.address = net.JoinHostPort(to.host, port)
	return to, nil
}

// open runs a client's opening handshake over a network connection: TLS first for wss://, then the upgrade.
func open(ctx context.Context, netConn net.Conn, to target, tlsConfig *tls.Config, random io.Reader,
	opts Options) (*Conn, error) {
	if to.secure {
		config := &tls.Config{}
		if tlsConfig != nil {
			config = tlsConfig.Clone()
		}
		if config.ServerName == "" {
			config.ServerName = to.host
		}
		config.MinVersion = max(config.MinVersion, tls.VersionTLS12)
		secured := tls.Client(netConn, config)
		if err := secured.HandshakeContext(ctx); err != nil {
			return nil, fmt.Errorf("ws: the TLS handshake: %w", err)
		}
		netConn = secured
	}
	var nonce [16]byte
	if _, err := io.ReadFull(random, nonce[:]); err != nil {
		return nil, fmt.Errorf("ws: making a key: %w", err)
	}
	key := base64.StdEncoding.EncodeToString(nonce[:])
	request := "GET " + to.path + " HTTP/1.1\r\nHost: " + to.hostTag + "\r\nUpgrade: websocket\r\n" +
		"Connection: Upgrade\r\nSec-WebSocket-Key: " + key + "\r\nSec-WebSocket-Version: 13\r\n\r\n"
	if _, err := io.WriteString(netConn, request); err != nil {
		return nil, fmt.Errorf("ws: sending the handshake: %w", err)
	}
	// The answer is read under a cap, lifted once it is checked: the same reader then carries the frames after it.
	answerBytes := &io.LimitedReader{R: netConn, N: maxAnswer}
	reader := bufio.NewReader(answerBytes)
	answer, err := http.ReadResponse(reader, &http.Request{Method: http.MethodGet})
	switch {
	case err != nil && answerBytes.N <= 0:
		return nil, fmt.Errorf("%w: an answer over %d bytes", ErrBadHandshake, maxAnswer)
	case err != nil:
		return nil, fmt.Errorf("%w: the answer doesn't read: %w", ErrBadHandshake, err)
	}
	if err := checkAnswer(answer, key); err != nil {
		return nil, err
	}
	answerBytes.N = math.MaxInt64
	return newConn(netConn, reader, roleClient, opts, random), nil
}

// checkAnswer checks a server's answer to the opening handshake, as RFC 6455 section 4.1 gives it.
func checkAnswer(answer *http.Response, key string) error {
	switch {
	case answer.StatusCode != http.StatusSwitchingProtocols:
		return fmt.Errorf("%w: the answer isn't 101", ErrBadHandshake)
	case !hasToken(answer.Header, "Upgrade", "websocket"):
		return fmt.Errorf("%w: no upgrade to websocket", ErrBadHandshake)
	case !hasToken(answer.Header, "Connection", "upgrade"):
		return fmt.Errorf("%w: no upgrade in Connection", ErrBadHandshake)
	case answer.Header.Get("Sec-WebSocket-Accept") != acceptKey(key):
		return fmt.Errorf("%w: an accept that doesn't answer the key", ErrBadHandshake)
	case answer.Header.Get("Sec-WebSocket-Extensions") != "", answer.Header.Get("Sec-WebSocket-Protocol") != "":
		return fmt.Errorf("%w: an extension or subprotocol no one asked for", ErrBadHandshake)
	}
	return nil
}
