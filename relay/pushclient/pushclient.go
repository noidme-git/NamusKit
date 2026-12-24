// Package pushclient sends requests to a push relay, from a service beside a relay: one that tells a person a saved
// search has a match, sends a moderation notice, or checks that the push relay answers. Each request is sealed to the
// relay's key with package pushenv, posted to the relay's URL, and its answer opened; only an answer sealed for that
// very request counts.
//
// A request is one JSON object: the fields the caller gives, with the request's ID, the time and the operation beside
// them, as "id", "ts" and "op". The client reads nothing else in the fields, and nothing in the answer: it gives the
// answer's JSON to the caller, who knows what the operation's answer means.
//
// Level: organism.
package pushclient

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"time"

	"github.com/noidme-git/NamusKit/relay/pushenv"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// Error is a refusal of the package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrOptions is options no client takes: a URL that isn't an absolute http or https URL, or a time limit or a
	// count of tries below zero.
	ErrOptions Error = "pushclient: options out of range"
	// ErrFields is fields that don't make a JSON object.
	ErrFields Error = "pushclient: fields that make no JSON"
	// ErrNoAnswer is a request the relay didn't answer.
	ErrNoAnswer Error = "pushclient: no answer from the push relay"
)

// The time limit and tries a client keeps to when Options don't say.
const (
	// DefaultTimeout is how long one try waits for its answer.
	DefaultTimeout = 15 * time.Second
	// DefaultTries is how many times a client posts one request at most.
	DefaultTries = 3
)

// errTimedOut is the cause a try's context ends with when its time limit passes.
var errTimedOut = errors.New("pushclient: timed out")

// Clock is the time a client stamps requests with and waits by: package ws's clock, so one clock serves every
// service beside a relay. A client calls it from every goroutine that sends, so it must be safe for concurrent use.
type Clock = ws.Clock

// systemClock is the computer's own clock.
type systemClock struct{}

// Now is the computer's time.
func (systemClock) Now() time.Time { return time.Now() }

// After returns a channel that receives the time once d has passed.
func (systemClock) After(d time.Duration) <-chan time.Time { return time.After(d) }

// Options say which relay a client sends to, and how.
type Options struct {
	// URL is where every request is posted: an absolute http or https URL, the relay's own. It has no default.
	URL string
	// Key is the relay's key requests are sealed to.
	Key pushenv.ServerKey
	// Labels are the labels the relay's format is bound to, from its configuration. They have no default.
	Labels pushenv.Labels
	// Timeout is how long one try waits for its answer, from posting it to the answer's last byte, on Clock; zero
	// means DefaultTimeout.
	Timeout time.Duration
	// Tries is how many times the client posts one request at most, the first included; zero means DefaultTries.
	Tries int
	// Clock is the time requests are stamped with and the client waits by; nil means the system's.
	Clock Clock
	// Random is where request IDs come from; nil means crypto/rand.
	Random io.Reader
	// Transport carries the client's requests; nil means http.DefaultTransport.
	Transport http.RoundTripper
}

// Client sends requests to one push relay. Make one with New. Several goroutines may send through it at once.
type Client struct {
	url      string
	key      pushenv.ServerKey
	envelope pushenv.Envelope
	timeout  time.Duration
	tries    int
	clock    Clock
	random   io.Reader
	http     *http.Client
}

// New makes a client of the relay opts name. It returns ErrOptions for a URL it can't post to or a time limit or count
// of tries below zero, and pushenv.ErrLabels for a label left empty.
func New(opts Options) (*Client, error) {
	target, err := url.Parse(opts.URL)
	if err != nil || !target.IsAbs() || target.Host == "" || (target.Scheme != "http" && target.Scheme != "https") ||
		opts.Timeout < 0 || opts.Tries < 0 {
		return nil, ErrOptions
	}
	envelope, err := pushenv.New(opts.Labels)
	if err != nil {
		return nil, err
	}
	if opts.Timeout == 0 {
		opts.Timeout = DefaultTimeout
	}
	if opts.Tries == 0 {
		opts.Tries = DefaultTries
	}
	if opts.Clock == nil {
		opts.Clock = systemClock{}
	}
	if opts.Random == nil {
		opts.Random = rand.Reader
	}
	if opts.Transport == nil {
		opts.Transport = http.DefaultTransport
	}
	return &Client{url: opts.URL, key: opts.Key, envelope: envelope, timeout: opts.Timeout, tries: opts.Tries,
		clock: opts.Clock, random: opts.Random, http: &http.Client{Transport: opts.Transport}}, nil
}

// Send sends a request of op with fields, and returns the JSON of the relay's answer to it.
func (c *Client) Send(ctx context.Context, op string, fields map[string]any) ([]byte, error) {
	id, err := pushenv.NewRequestID(c.random)
	if err != nil {
		return nil, err
	}
	object := make(map[string]any, len(fields)+3)
	for name, value := range fields {
		object[name] = value
	}
	object["id"] = base64.RawURLEncoding.EncodeToString(id[:])
	object["ts"] = c.clock.Now().Unix()
	object["op"] = op
	text, err := json.Marshal(object)
	if err != nil {
		return nil, ErrFields
	}
	sealed, err := c.envelope.Seal(text, id, c.key)
	if err != nil {
		return nil, err
	}
	ctx, stop := c.limited(ctx)
	defer stop()
	request, err := http.NewRequestWithContext(ctx, http.MethodPost, c.url, bytes.NewReader(sealed.Body))
	if err != nil {
		return nil, ErrOptions
	}
	request.Header.Set("Content-Type", "application/octet-stream")
	response, err := c.http.Do(request)
	if err != nil {
		return nil, ErrNoAnswer
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("%w: status %d", ErrNoAnswer, response.StatusCode)
	}
	answer, err := io.ReadAll(io.LimitReader(response.Body, pushenv.AnswerSize+1))
	if err != nil {
		return nil, ErrNoAnswer
	}
	return sealed.OpenAnswer(answer)
}

// limited is ctx, ended with errTimedOut as its cause once the client's time limit passes on its clock, and what stops
// it. The limit's timer is set before limited returns, so a clock a test moves by hand sees it before the post.
func (c *Client) limited(ctx context.Context) (context.Context, func()) {
	limited, cancel := context.WithCancelCause(ctx)
	expired := c.clock.After(c.timeout)
	go func() {
		select {
		case <-expired:
			cancel(errTimedOut)
		case <-limited.Done():
		}
	}()
	return limited, func() { cancel(nil) }
}
