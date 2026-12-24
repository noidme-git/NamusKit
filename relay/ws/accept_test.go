package ws_test

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/noidme-git/NamusKit/relay/ws"
)

func TestAcceptAnswersTheKeyAsRFC6455Shows(t *testing.T) {
	// RFC 6455, section 1.3: a client's key of "dGhlIHNhbXBsZSBub25jZQ==" is answered with
	// "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=".
	tests := []struct {
		name       string
		upgrade    string
		connection []string
	}{
		{"as the RFC writes it", "websocket", []string{"Upgrade"}},
		{"in other cases", "WebSocket", []string{"upgrade"}},
		{"among other tokens", "websocket", []string{"keep-alive, Upgrade"}},
		{"on a second header line", "websocket", []string{"keep-alive", "Upgrade"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			request := upgradeRequest("dGhlIHNhbXBsZSBub25jZQ==")
			request.Header.Set("Upgrade", test.upgrade)
			request.Header["Connection"] = test.connection
			_, client := acceptOver(t, request, options())
			response := client.response
			if response.StatusCode != http.StatusSwitchingProtocols {
				t.Fatalf("status %d, want 101", response.StatusCode)
			}
			for header, want := range map[string]string{
				"Sec-WebSocket-Accept": "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=",
				"Upgrade":              "websocket",
				"Connection":           "Upgrade",
			} {
				if got := response.Header.Get(header); got != want {
					t.Errorf("%s: %q, want %q", header, got, want)
				}
			}
		})
	}
}

func TestAcceptRefusesABadUpgrade(t *testing.T) {
	tests := []struct {
		name    string
		change  func(r *http.Request)
		status  int
		version string // the Sec-WebSocket-Version the refusal names, if any
	}{
		{"a plain GET", func(r *http.Request) {
			for _, header := range []string{"Upgrade", "Connection", "Sec-WebSocket-Key", "Sec-WebSocket-Version"} {
				r.Header.Del(header)
			}
		}, http.StatusBadRequest, ""},
		{"a POST", func(r *http.Request) { r.Method = http.MethodPost }, http.StatusMethodNotAllowed, ""},
		{"HTTP/1.0", func(r *http.Request) { r.Proto, r.ProtoMajor, r.ProtoMinor = "HTTP/1.0", 1, 0 }, http.StatusBadRequest, ""},
		{"an upgrade to another protocol", func(r *http.Request) { r.Header.Set("Upgrade", "h2c") }, http.StatusBadRequest, ""},
		{"no upgrade in Connection", func(r *http.Request) { r.Header.Set("Connection", "keep-alive") }, http.StatusBadRequest, ""},
		{"no key", func(r *http.Request) { r.Header.Del("Sec-WebSocket-Key") }, http.StatusBadRequest, ""},
		{"a key that isn't base64", func(r *http.Request) { r.Header.Set("Sec-WebSocket-Key", "not base64!!") }, http.StatusBadRequest, ""},
		{"a key of 15 bytes", func(r *http.Request) { r.Header.Set("Sec-WebSocket-Key", "AAAAAAAAAAAAAAAAAAAA") }, http.StatusBadRequest, ""},
		{"another version", func(r *http.Request) { r.Header.Set("Sec-WebSocket-Version", "8") }, http.StatusUpgradeRequired, "13"},
		{"no version", func(r *http.Request) { r.Header.Del("Sec-WebSocket-Version") }, http.StatusUpgradeRequired, "13"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			request := upgradeRequest("dGhlIHNhbXBsZSBub25jZQ==")
			test.change(request)
			recorder := httptest.NewRecorder()
			conn, err := ws.Accept(recorder, request, options())
			if err == nil || conn != nil {
				t.Fatalf("accepted: %v, %v", conn, err)
			}
			if recorder.Code != test.status {
				t.Errorf("status %d, want %d", recorder.Code, test.status)
			}
			if got := recorder.Header().Get("Sec-WebSocket-Version"); got != test.version {
				t.Errorf("Sec-WebSocket-Version %q, want %q", got, test.version)
			}
			if got := recorder.Header().Get("Sec-WebSocket-Accept"); got != "" {
				t.Errorf("a refusal carries Sec-WebSocket-Accept %q", got)
			}
		})
	}
}

func TestAcceptRefusesOptionsWithoutAMessageLimit(t *testing.T) {
	recorder := httptest.NewRecorder()
	opts := options()
	opts.MaxMessage = 0
	if conn, err := ws.Accept(recorder, upgradeRequest("dGhlIHNhbXBsZSBub25jZQ=="), opts); err == nil || conn != nil {
		t.Fatalf("accepted without a limit: %v, %v", conn, err)
	}
	if recorder.Code != http.StatusInternalServerError {
		t.Errorf("status %d, want 500", recorder.Code)
	}
}
