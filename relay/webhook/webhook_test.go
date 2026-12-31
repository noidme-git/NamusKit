package webhook

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

// The words a test's webhook URL and credential hold, which no error may repeat.
const (
	hiddenToken      = "tok3n-in-the-url"
	hiddenCredential = "Bearer cred3ntial"
)

// posted is what a test's service was sent.
type posted struct {
	method, path, query, contentType, authorization string
	body                                            []byte
}

// service is a test's webhook service on loopback: it records each post and answers with status.
func service(t *testing.T, status int) (*httptest.Server, <-chan posted) {
	t.Helper()
	posts := make(chan posted, 4)
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		posts <- posted{method: r.Method, path: r.URL.Path, query: r.URL.RawQuery,
			contentType: r.Header.Get("Content-Type"), authorization: r.Header.Get("Authorization"), body: body}
		w.WriteHeader(status)
	}))
	t.Cleanup(server.Close)
	return server, posts
}

// hookURL is server's URL for a webhook, with the credential in its query, as many services give one.
func hookURL(server *httptest.Server) string {
	return server.URL + "/hooks/alerts?token=" + hiddenToken
}

// TestAPostReachesTheService: a post goes to the URL as a POST of JSON, with the body as it was given and the headers
// the service asks for, and a 2xx answer is success.
func TestAPostReachesTheService(t *testing.T) {
	for _, status := range []int{http.StatusOK, http.StatusAccepted, http.StatusNoContent} {
		server, posts := service(t, status)
		hook, err := New(hookURL(server), Options{Header: http.Header{"Authorization": {hiddenCredential}}})
		if err != nil {
			t.Fatalf("New: %v", err)
		}
		body := []byte(`{"text":"a clock is due"}`)
		if err := hook.Post(context.Background(), body); err != nil {
			t.Fatalf("answered %d, Post = %v; want success", status, err)
		}
		got := <-posts
		want := posted{method: http.MethodPost, path: "/hooks/alerts", query: "token=" + hiddenToken,
			contentType: "application/json", authorization: hiddenCredential, body: body}
		if got.method != want.method || got.path != want.path || got.query != want.query ||
			got.contentType != want.contentType || got.authorization != want.authorization ||
			string(got.body) != string(want.body) {
			t.Errorf("the service was sent %+v, want %+v", got, want)
		}
	}
}

// TestAnAnswerOutside2xxIsAFailure: an answer outside 2xx, a redirect among them, which a Webhook never follows, fails
// the post with ErrStatus and the status, and the failure's words hold neither the URL nor the credential.
func TestAnAnswerOutside2xxIsAFailure(t *testing.T) {
	for _, status := range []int{http.StatusFound, http.StatusBadRequest, http.StatusUnauthorized,
		http.StatusServiceUnavailable} {
		server, posts := service(t, status)
		hook, err := New(hookURL(server), Options{Header: http.Header{"Authorization": {hiddenCredential}}})
		if err != nil {
			t.Fatalf("New: %v", err)
		}
		err = hook.Post(context.Background(), []byte(`{}`))
		var answered StatusError
		if !errors.Is(err, ErrStatus) || !errors.As(err, &answered) || answered.Status != status {
			t.Errorf("answered %d, Post = %v; want ErrStatus with the status", status, err)
		}
		holdsNothingHidden(t, err, server)
		if got := len(posts); got != 1 {
			t.Errorf("answered %d, the service was asked %d times; want once, with no redirect followed", status,
				got)
		}
	}
}

// TestAServiceThatDoesntAnswerFails: a service that's gone, or that doesn't answer within the Webhook's timeout,
// fails the post with ErrNoAnswer, in words that hold neither the URL nor the credential; and the post gives up at
// its timeout, not later.
func TestAServiceThatDoesntAnswerFails(t *testing.T) {
	t.Run("gone", func(t *testing.T) {
		server, _ := service(t, http.StatusOK)
		address := hookURL(server)
		server.Close()
		hook, err := New(address, Options{Header: http.Header{"Authorization": {hiddenCredential}}})
		if err != nil {
			t.Fatalf("New: %v", err)
		}
		err = hook.Post(context.Background(), []byte(`{}`))
		if !errors.Is(err, ErrNoAnswer) {
			t.Errorf("Post = %v, want ErrNoAnswer", err)
		}
		holdsNothingHidden(t, err, server)
	})
	t.Run("slow", func(t *testing.T) {
		release := make(chan struct{})
		server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			select {
			case <-r.Context().Done():
			case <-release:
			}
		}))
		t.Cleanup(server.Close)
		t.Cleanup(func() { close(release) })
		hook, err := New(hookURL(server), Options{Timeout: 50 * time.Millisecond})
		if err != nil {
			t.Fatalf("New: %v", err)
		}
		done := make(chan error, 1)
		go func() { done <- hook.Post(context.Background(), []byte(`{}`)) }()
		select {
		case err := <-done:
			if !errors.Is(err, ErrNoAnswer) || !errors.Is(err, context.DeadlineExceeded) {
				t.Errorf("Post = %v, want ErrNoAnswer at its timeout", err)
			}
			holdsNothingHidden(t, err, server)
		case <-time.After(10 * time.Second):
			t.Fatal("Post didn't give up at its timeout")
		}
	})
}

// TestOnlyAURLItPostsToIsTaken: New takes an https URL, or http to a loopback address written as one, so cleartext
// goes no further than the machine; and refuses with ErrURL one of another scheme, with user info, a fragment or no
// host, an opaque one, and http to a name or another address.
func TestOnlyAURLItPostsToIsTaken(t *testing.T) {
	for _, taken := range []string{"https://hooks.example.org/alerts?token=x", "https://hooks.example.org",
		"http://[::1]:8080/alerts", "http://[::1]/alerts"} {
		if _, err := New(taken, Options{}); err != nil {
			t.Errorf("New(%q) = %v, want it taken", taken, err)
		}
	}
	for _, refused := range []string{"", "hooks.example.org/alerts", "ftp://hooks.example.org/alerts",
		"https://user:secret@hooks.example.org/alerts", "https://hooks.example.org/alerts#part", "https:///alerts",
		"https:hooks.example.org", "http://hooks.example.org/alerts", "http://localhost/alerts",
		"http://192.0.2.10/alerts", "http://[2001:db8::1]/alerts", "https://hooks.example.org/%zz"} {
		if _, err := New(refused, Options{}); !errors.Is(err, ErrURL) {
			t.Errorf("New(%q) = %v, want ErrURL", refused, err)
		}
	}
}

// TestTheHeadersAreTheWebhooksOwn: the headers New is given are copied, so a caller that changes its own map later
// changes nothing a Webhook sends.
func TestTheHeadersAreTheWebhooksOwn(t *testing.T) {
	server, posts := service(t, http.StatusOK)
	header := http.Header{"Authorization": {hiddenCredential}}
	hook, err := New(hookURL(server), Options{Header: header})
	if err != nil {
		t.Fatalf("New: %v", err)
	}
	header.Set("Authorization", "changed")
	if err := hook.Post(context.Background(), []byte(`{}`)); err != nil {
		t.Fatalf("Post: %v", err)
	}
	if got := (<-posts).authorization; got != hiddenCredential {
		t.Errorf("the service was sent the credential %q, want the one New was given", got)
	}
}

// holdsNothingHidden fails t when err's words hold the URL's credential, the header's, a URL at all, or the address
// of server, the service it posted to.
func holdsNothingHidden(t *testing.T, err error, server *httptest.Server) {
	t.Helper()
	if err == nil {
		return
	}
	for _, hidden := range []string{hiddenToken, hiddenCredential, "http://", server.Listener.Addr().String()} {
		if strings.Contains(err.Error(), hidden) {
			t.Errorf("the failure %q holds %q", err.Error(), hidden)
		}
	}
}
