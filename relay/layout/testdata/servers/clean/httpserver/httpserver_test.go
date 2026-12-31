package httpserver

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

// A test serves as it likes: the rule reads only a package's non-test files.
func TestServe(t *testing.T) {
	server := httptest.NewServer(http.NotFoundHandler())
	defer server.Close()
	bare := &http.Server{Handler: http.NotFoundHandler()}
	_ = bare
	go func() { _ = http.ListenAndServe(":0", nil) }()
}
