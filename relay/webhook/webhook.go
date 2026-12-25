package webhook

import (
	"bytes"
	"context"
	"io"
	"net/http"
	"net/netip"
	"net/url"
	"strconv"
	"strings"
	"time"
)

// Error is a failure of a Webhook's, in fixed words.
type Error string

// Error renders the failure.
func (e Error) Error() string { return string(e) }

const (
	// ErrURL is a URL a Webhook doesn't post to: one that doesn't parse, of a scheme other than https and http, with
	// user info, a fragment or no host, an opaque one, or http to anything but a loopback address written as one.
	ErrURL Error = "webhook: not a URL it posts to: https, or http to a loopback address, with no user info or fragment"
	// ErrNoAnswer is a service that didn't answer: one that couldn't be reached, or that didn't answer within the
	// Webhook's timeout or the post's context.
	ErrNoAnswer Error = "webhook: the service didn't answer"
	// ErrStatus is a service that answered with a status outside 2xx, a redirect among them; a StatusError gives it.
	ErrStatus Error = "webhook: the service answered with a status outside 2xx"
)

// StatusError is a service's answer with a status outside 2xx. errors.Is matches it with ErrStatus.
type StatusError struct {
	// Status is the answer's status code.
	Status int
}

// Error renders the failure with the status, never the URL.
func (s StatusError) Error() string {
	return string(ErrStatus) + ": " + strconv.Itoa(s.Status)
}

// Is reports whether target is ErrStatus.
func (s StatusError) Is(target error) bool {
	return target == ErrStatus
}

// failure is a post that failed, in the fixed words of words, over cause, which errors.Is and errors.As reach but
// whose words it never shows: cause may name the URL, the address it reached, or what a header held.
type failure struct {
	words Error
	cause error
}

// Error renders the failure's fixed words.
func (f failure) Error() string { return string(f.words) }

// Unwrap gives the fixed words and the cause, for errors.Is and errors.As.
func (f failure) Unwrap() []error { return []error{f.words, f.cause} }

// DefaultTimeout is how long a post may take, from its connection to the end of its answer, unless Options say
// otherwise.
const DefaultTimeout = 10 * time.Second

// maxAnswer is how much of a service's answer a Webhook reads, so its connection can carry the next post, before it
// lets the rest go.
const maxAnswer = 64 << 10

// Options say what a Webhook sends with each post and how.
type Options struct {
	// Header holds the headers the service asks for, such as its credential in Authorization; nil for none. A
	// Webhook sets Content-Type itself.
	Header http.Header
	// Transport carries the posts; nil means http.DefaultTransport.
	Transport http.RoundTripper
	// Timeout is how long a post may take, from its connection to the end of its answer; zero or less means
	// DefaultTimeout.
	Timeout time.Duration
}

// Webhook posts JSON to one service's URL. Make one with New. Several goroutines may use it at once.
type Webhook struct {
	url     string
	header  http.Header
	client  *http.Client
	timeout time.Duration
}

// New makes a Webhook that posts to rawURL, with o's headers, which it copies. It returns ErrURL for a URL it doesn't
// post to (see ErrURL): never with the URL in its words.
func New(rawURL string, o Options) (*Webhook, error) {
	if !postsTo(rawURL) {
		return nil, ErrURL
	}
	transport := o.Transport
	if transport == nil {
		transport = http.DefaultTransport
	}
	timeout := o.Timeout
	if timeout <= 0 {
		timeout = DefaultTimeout
	}
	return &Webhook{url: rawURL, header: o.Header.Clone(), timeout: timeout, client: &http.Client{Transport: transport,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}}, nil
}

// Post posts body, which the caller has written as JSON, within ctx and the Webhook's timeout, and returns nil once
// the service answers with a 2xx status. It fails with ErrNoAnswer for a service that doesn't answer in time or can't
// be reached, and with a StatusError for an answer outside 2xx: a redirect is one, as a Webhook follows none.
func (w *Webhook) Post(ctx context.Context, body []byte) error {
	ctx, cancel := context.WithTimeout(ctx, w.timeout)
	defer cancel()
	request, err := http.NewRequestWithContext(ctx, http.MethodPost, w.url, bytes.NewReader(body))
	if err != nil {
		return failure{words: ErrNoAnswer, cause: err}
	}
	if w.header != nil {
		request.Header = w.header.Clone()
	}
	request.Header.Set("Content-Type", "application/json")
	response, err := w.client.Do(request)
	if err != nil {
		return failure{words: ErrNoAnswer, cause: err}
	}
	defer response.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(response.Body, maxAnswer))
	if response.StatusCode < 200 || response.StatusCode > 299 {
		return StatusError{Status: response.StatusCode}
	}
	return nil
}

// postsTo reports whether rawURL is one a Webhook posts to: https, with a host and no user info, fragment or opaque
// part; or http to a loopback address written as one.
func postsTo(rawURL string) bool {
	parsed, err := url.Parse(rawURL)
	if err != nil || parsed.User != nil || strings.ContainsRune(rawURL, '#') || parsed.Opaque != "" ||
		parsed.Hostname() == "" {
		return false
	}
	switch parsed.Scheme {
	case "https":
		return true
	case "http":
		address, err := netip.ParseAddr(parsed.Hostname())
		return err == nil && address.IsLoopback()
	}
	return false
}
