package monitor

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/netip"
	"net/url"
	"strconv"
	"strings"
)

// maxDocument is the largest information document (NIP-11) a canary reads, in bytes.
const maxDocument = 64 << 10

// NIP11 is a canary of a relay's information document (NIP-11) at documentURL, the relay's own URL with https://
// in place of wss://, or http:// to a loopback address in place of ws://. It asks for the document as NIP-11 says, with
// a GET that accepts application/nostr+json, and passes when the relay answers 200 with a JSON object, whose name is
// wantName when wantName isn't empty. transport carries its requests, nil meaning http.DefaultTransport; it follows
// no redirect. It returns ErrOptions for no name, or a URL it doesn't take: one of another scheme, with user info or
// a fragment, or http:// to anything but a loopback address written as one.
func NIP11(name, documentURL, wantName string, transport http.RoundTripper) (Canary, error) {
	if name == "" || checkHTTPURL(documentURL) != nil {
		return Canary{}, ErrOptions
	}
	client := httpClient(transport)
	return Canary{Name: name, Check: func(ctx context.Context) error {
		response, err := ask(ctx, client, http.MethodGet, documentURL, "application/nostr+json")
		if err != nil {
			return failed("the relay's document didn't answer", err)
		}
		defer response.Body.Close()
		if response.StatusCode != http.StatusOK {
			return failed("the relay's document answered "+strconv.Itoa(response.StatusCode), nil)
		}
		body, err := io.ReadAll(io.LimitReader(response.Body, maxDocument+1))
		switch {
		case err != nil:
			return failed("the relay's document didn't answer", err)
		case len(body) > maxDocument:
			return failed("the relay's document is over 64 KiB", nil)
		}
		var document map[string]json.RawMessage
		if json.Unmarshal(body, &document) != nil || document == nil {
			return failed("the relay's document isn't a JSON object", nil)
		}
		var named string
		if wantName != "" && (json.Unmarshal(document["name"], &named) != nil || named != wantName) {
			return failed("the relay's document names another relay", nil)
		}
		return nil
	}}, nil
}

// Head is a canary of a blob server: it asks for the blob at blobURL with a HEAD, as a client asks whether a server
// has a blob (BUD-01), and passes when the server answers 200. blobURL is the blob's address on the server, its
// SHA-256 in hex after the server's URL: an https:// URL, or http:// to a loopback address. transport carries its
// requests, nil meaning http.DefaultTransport; it follows no redirect. It returns ErrOptions for no name, or a URL
// NIP11 doesn't take.
func Head(name, blobURL string, transport http.RoundTripper) (Canary, error) {
	if name == "" || checkHTTPURL(blobURL) != nil {
		return Canary{}, ErrOptions
	}
	client := httpClient(transport)
	return Canary{Name: name, Check: func(ctx context.Context) error {
		response, err := ask(ctx, client, http.MethodHead, blobURL, "")
		if err != nil {
			return failed("the blob server didn't answer", err)
		}
		_ = response.Body.Close()
		if response.StatusCode != http.StatusOK {
			return failed("the blob server answered "+strconv.Itoa(response.StatusCode), nil)
		}
		return nil
	}}, nil
}

// ask sends a request of method to target, with an Accept header when accept isn't empty, within ctx.
func ask(ctx context.Context, client *http.Client, method, target, accept string) (*http.Response, error) {
	request, err := http.NewRequestWithContext(ctx, method, target, nil)
	if err != nil {
		return nil, err
	}
	if accept != "" {
		request.Header.Set("Accept", accept)
	}
	return client.Do(request)
}

// httpClient is a client over transport, nil meaning http.DefaultTransport, that follows no redirect: a canary checks
// the server it names, and a redirect is an answer of its own.
func httpClient(transport http.RoundTripper) *http.Client {
	if transport == nil {
		transport = http.DefaultTransport
	}
	return &http.Client{Transport: transport,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
}

// checkHTTPURL refuses a URL a canary or a webhook doesn't send to: one that doesn't parse, of a scheme other than
// https and http, with user info, a fragment or no host, or http:// to anything but a loopback address written as one,
// as package ws takes ws:// only to one: cleartext goes no further than the machine.
func checkHTTPURL(rawURL string) error {
	parsed, err := url.Parse(rawURL)
	if err != nil || parsed.User != nil || strings.ContainsRune(rawURL, '#') || parsed.Hostname() == "" ||
		parsed.Opaque != "" {
		return ErrOptions
	}
	switch parsed.Scheme {
	case "https":
		return nil
	case "http":
		if address, err := netip.ParseAddr(parsed.Hostname()); err == nil && address.IsLoopback() {
			return nil
		}
	}
	return ErrOptions
}
