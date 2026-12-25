package webhook

import (
	"context"
	"errors"
	"io/fs"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/noidme-git/NamusKit/relay/config"
)

// secretNamed is the secret an instance file names "#secret:" and name.
func secretNamed(t *testing.T, name string) config.Secret {
	t.Helper()
	var secret config.Secret
	if err := secret.UnmarshalText([]byte("#secret:" + name)); err != nil {
		t.Fatal(err)
	}
	return secret
}

// secretFiles reads the secrets values gives, by their names, as their files hold them; and fails with
// fs.ErrNotExist, as a file that's gone does, for any other.
func secretFiles(t *testing.T, values map[string]string) func(config.Secret) ([]byte, error) {
	return func(secret config.Secret) ([]byte, error) {
		for name, value := range values {
			if secret == secretNamed(t, name) {
				return []byte(value), nil
			}
		}
		return nil, fs.ErrNotExist
	}
}

// TestOpenPostsToTheWebhookItsSecretsName: Open reads the URL, and the Authorization header when the webhook names
// one, from their secrets, each without the spaces and newlines its file holds around it, and posts there with that
// header beside the headers its options give.
func TestOpenPostsToTheWebhookItsSecretsName(t *testing.T) {
	tests := []struct {
		name              string
		authorization     bool
		credentialFile    string
		wantAuthorization string
	}{
		{"a service that asks for no credential", false, "", ""},
		{"a service that asks for one", true, hiddenCredential + "\n", hiddenCredential},
		{"a credential with spaces around it", true, "  " + hiddenCredential + " \r\n", hiddenCredential},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			server, posts := service(t, http.StatusOK)
			named := config.Webhook{URL: secretNamed(t, "alerts-webhook")}
			if tc.authorization {
				named.Authorization = secretNamed(t, "alerts-token")
			}
			read := secretFiles(t, map[string]string{"alerts-webhook": hookURL(server) + "\n",
				"alerts-token": tc.credentialFile})
			hook, err := Open(named, read, Options{Header: http.Header{"X-Service": {"alerts"}}})
			if err != nil {
				t.Fatalf("Open: %v", err)
			}
			if err := hook.Post(context.Background(), []byte(`{}`)); err != nil {
				t.Fatalf("Post: %v", err)
			}
			got := <-posts
			if got.path != "/hooks/alerts" || got.query != "token="+hiddenToken ||
				got.authorization != tc.wantAuthorization {
				t.Errorf("the service was sent %+v; want the post at the secret's URL, with Authorization %q", got,
					tc.wantAuthorization)
			}
		})
	}
}

// TestOpenKeepsTheHeadersItsOptionsGive: the Authorization header Open adds goes beside the headers its options give,
// which reach the service too, and Open changes nothing in the caller's own map.
func TestOpenKeepsTheHeadersItsOptionsGive(t *testing.T) {
	var seen http.Header
	server := httptestServer(t, func(r *http.Request) { seen = r.Header.Clone() })
	header := http.Header{"X-Service": {"alerts"}}
	named := config.Webhook{URL: secretNamed(t, "alerts-webhook"), Authorization: secretNamed(t, "alerts-token")}
	hook, err := Open(named, secretFiles(t, map[string]string{"alerts-webhook": server.URL + "/hooks",
		"alerts-token": hiddenCredential}), Options{Header: header})
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	if err := hook.Post(context.Background(), []byte(`{}`)); err != nil {
		t.Fatalf("Post: %v", err)
	}
	if seen.Get("X-Service") != "alerts" || seen.Get("Authorization") != hiddenCredential {
		t.Errorf("the service was sent the headers %v; want X-Service and the credential", seen)
	}
	if len(header) != 1 || header.Get("Authorization") != "" {
		t.Errorf("Open changed the caller's headers: %v", header)
	}
}

// TestOpenRefusesSecretsItCantPostWith: Open refuses a secret it can't read, over the reader's error, naming which
// secret; a secret that isn't one line of text, as a URL or a header's value must be, with ErrSecret; and a URL it
// doesn't post to, with ErrURL; never with a secret's value in its words.
func TestOpenRefusesSecretsItCantPostWith(t *testing.T) {
	named := config.Webhook{URL: secretNamed(t, "alerts-webhook"), Authorization: secretNamed(t, "alerts-token")}
	url := "https://hooks.example.org/alerts?token=" + hiddenToken
	tests := []struct {
		name      string
		secrets   map[string]string
		want      error
		wantWords string
	}{
		{"a URL whose secret can't be read", map[string]string{"alerts-token": hiddenCredential}, fs.ErrNotExist,
			"webhook: its URL's secret can't be read: file does not exist"},
		{"a credential whose secret can't be read", map[string]string{"alerts-webhook": url}, fs.ErrNotExist,
			"webhook: its Authorization header's secret can't be read: file does not exist"},
		{"an empty URL", map[string]string{"alerts-webhook": " \n", "alerts-token": hiddenCredential}, ErrSecret,
			"webhook: a secret that isn't one line of text (its URL)"},
		{"a URL of two lines", map[string]string{"alerts-webhook": url + "\n" + url, "alerts-token": hiddenCredential},
			ErrSecret, "webhook: a secret that isn't one line of text (its URL)"},
		{"a credential of two lines", map[string]string{"alerts-webhook": url,
			"alerts-token": hiddenCredential + "\nX-Other: " + hiddenToken}, ErrSecret,
			"webhook: a secret that isn't one line of text (its Authorization header)"},
		{"a credential with a control character", map[string]string{"alerts-webhook": url,
			"alerts-token": hiddenCredential + "\x00"}, ErrSecret,
			"webhook: a secret that isn't one line of text (its Authorization header)"},
		{"a URL over cleartext", map[string]string{"alerts-webhook": "http://hooks.example.org/alerts?token=" +
			hiddenToken, "alerts-token": hiddenCredential}, ErrURL, string(ErrURL)},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			_, err := Open(named, secretFiles(t, tc.secrets), Options{})
			if !errors.Is(err, tc.want) || err.Error() != tc.wantWords {
				t.Fatalf("Open = %v, want %q", err, tc.wantWords)
			}
			for _, hidden := range []string{hiddenToken, hiddenCredential, "hooks.example.org"} {
				if strings.Contains(err.Error(), hidden) {
					t.Errorf("the refusal %q holds %q", err.Error(), hidden)
				}
			}
		})
	}
}

// TestAFailedPostHoldsNoURLAnywhereInItsChain: a webhook's URL may hold the service's credential, so no error in the
// chain of a post that failed holds it, not even the cause errors.Is and errors.As reach behind the fixed words.
func TestAFailedPostHoldsNoURLAnywhereInItsChain(t *testing.T) {
	server, _ := service(t, http.StatusOK)
	address := hookURL(server)
	server.Close()
	hook, err := New(address, Options{})
	if err != nil {
		t.Fatalf("New: %v", err)
	}
	err = hook.Post(context.Background(), []byte(`{}`))
	if !errors.Is(err, ErrNoAnswer) {
		t.Fatalf("Post = %v, want ErrNoAnswer", err)
	}
	for _, link := range chainOf(err) {
		for _, hidden := range []string{hiddenToken, "http://", "/hooks/alerts"} {
			if strings.Contains(link.Error(), hidden) {
				t.Errorf("an error in the chain, %T, holds %q", link, hidden)
			}
		}
	}
}

// chainOf is every error err's chain holds, err first: each that Unwrap gives, one or several.
func chainOf(err error) []error {
	if err == nil {
		return nil
	}
	chain := []error{err}
	switch wrapped := err.(type) {
	case interface{ Unwrap() error }:
		chain = append(chain, chainOf(wrapped.Unwrap())...)
	case interface{ Unwrap() []error }:
		for _, each := range wrapped.Unwrap() {
			chain = append(chain, chainOf(each)...)
		}
	}
	return chain
}

// httptestServer is a test's webhook service on loopback that hands each request to seen, and answers 204.
func httptestServer(t *testing.T, seen func(*http.Request)) *httptest.Server {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		seen(r)
		w.WriteHeader(http.StatusNoContent)
	}))
	t.Cleanup(server.Close)
	return server
}
