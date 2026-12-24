package ws

import (
	"crypto/sha1"
	"encoding/base64"
	"fmt"
	"net/http"
	"strings"
	"time"
)

// keyGUID is the GUID RFC 6455 appends to a client's key before hashing it into the server's answer.
const keyGUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

// Accept takes an HTTP request's upgrade to a WebSocket over, as a server: it checks the client's opening handshake,
// answers it, and returns the connection, which owns the request's network connection from then on. A handshake
// RFC 6455 doesn't allow is refused with an HTTP status (405 for a method other than GET, 426 naming version 13 for
// another version, 400 otherwise) and an error wrapping ErrBadHandshake. Accept offers no subprotocol or extension;
// it leaves the Origin to the caller, who checks it before calling when the server has a reason to.
func Accept(w http.ResponseWriter, r *http.Request, opts Options) (*Conn, error) {
	opts, err := opts.withDefaults()
	if err != nil {
		http.Error(w, http.StatusText(http.StatusInternalServerError), http.StatusInternalServerError)
		return nil, err
	}
	key, status, err := clientHandshake(r)
	if err != nil {
		switch status {
		case http.StatusUpgradeRequired:
			w.Header().Set("Sec-WebSocket-Version", "13")
		case http.StatusMethodNotAllowed:
			w.Header().Set("Allow", http.MethodGet)
		}
		http.Error(w, http.StatusText(status), status)
		return nil, err
	}
	netConn, buffered, err := http.NewResponseController(w).Hijack()
	if err != nil {
		http.Error(w, http.StatusText(http.StatusInternalServerError), http.StatusInternalServerError)
		return nil, fmt.Errorf("ws: taking the connection over: %w", err)
	}
	// An HTTP server may have left deadlines on the connection; from here on the connection's own waits time it.
	if err := netConn.SetDeadline(time.Time{}); err != nil {
		_ = netConn.Close()
		return nil, fmt.Errorf("ws: clearing the server's deadlines: %w", addressFree{err})
	}
	answer := "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
		"Sec-WebSocket-Accept: " + acceptKey(key) + "\r\n\r\n"
	if _, err = buffered.WriteString(answer); err == nil {
		err = buffered.Flush()
	}
	if err != nil {
		_ = netConn.Close()
		return nil, fmt.Errorf("ws: answering the handshake: %w", addressFree{err})
	}
	return newConn(netConn, buffered.Reader, roleServer, opts, nil), nil
}

// clientHandshake checks a client's opening handshake as RFC 6455 section 4.2.1 gives it, and returns its key, or
// the status to refuse it with and why.
func clientHandshake(r *http.Request) (key string, status int, err error) {
	switch {
	case r.Method != http.MethodGet:
		return "", http.StatusMethodNotAllowed, fmt.Errorf("%w: the method isn't GET", ErrBadHandshake)
	case r.ProtoMajor != 1 || r.ProtoMinor < 1:
		return "", http.StatusBadRequest, fmt.Errorf("%w: not HTTP/1.1", ErrBadHandshake)
	case !hasToken(r.Header, "Upgrade", "websocket"):
		return "", http.StatusBadRequest, fmt.Errorf("%w: no upgrade to websocket", ErrBadHandshake)
	case !hasToken(r.Header, "Connection", "upgrade"):
		return "", http.StatusBadRequest, fmt.Errorf("%w: no upgrade in Connection", ErrBadHandshake)
	case r.Header.Get("Sec-WebSocket-Version") != "13":
		return "", http.StatusUpgradeRequired, fmt.Errorf("%w: a version other than 13", ErrBadHandshake)
	}
	keys := r.Header.Values("Sec-WebSocket-Key")
	if len(keys) != 1 {
		return "", http.StatusBadRequest, fmt.Errorf("%w: not one key", ErrBadHandshake)
	}
	if nonce, err := base64.StdEncoding.DecodeString(keys[0]); err != nil || len(nonce) != 16 {
		return "", http.StatusBadRequest, fmt.Errorf("%w: a key that isn't 16 bytes in base64", ErrBadHandshake)
	}
	return keys[0], 0, nil
}

// hasToken reports whether any of a header's lines lists the token, in any case, among its comma-separated tokens.
func hasToken(header http.Header, name, token string) bool {
	for _, line := range header.Values(name) {
		for item := range strings.SplitSeq(line, ",") {
			if strings.EqualFold(strings.TrimSpace(item), token) {
				return true
			}
		}
	}
	return false
}

// acceptKey is the server's answer to a client's key: the key and RFC 6455's GUID, hashed with SHA-1, in base64.
// SHA-1 here is the protocol's checksum, not a security measure.
func acceptKey(key string) string {
	sum := sha1.Sum([]byte(key + keyGUID))
	return base64.StdEncoding.EncodeToString(sum[:])
}
