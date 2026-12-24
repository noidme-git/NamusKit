// Package pushclient sends requests to a push relay, from a service beside a relay: one that tells a person a saved
// search has a match, sends a moderation notice, or checks that the push relay answers. Each request is sealed to the
// relay's key with package pushenv, posted to the relay's URL, and its answer opened; only an answer sealed for that
// very request counts.
//
// A request is one JSON object: the fields the caller gives, with the request's ID, the time and the operation beside
// them, as "id", "ts" and "op". The client reads nothing else in the fields, and nothing in the answer: it gives the
// answer's JSON to the caller, who knows what the operation's answer means.
//
// Each try has a time limit, and a try that has no answer is tried again a few times, after waits that double, all on
// the clock Options give. A try again carries the same request ID, so a relay that remembers the IDs it answered
// tells it from a new request; it is stamped with the time of the try and sealed again.
//
// It logs what its operator may want to know through Options.Log: each try again, and each request that ends without
// an answer or is answered only after a try again. Its lines hold counts, statuses, waits and fixed words, never a
// request's fields, ID or JSON, an answer, or the relay's URL, labels or key: a request through a public pass carries
// a key and a proof that, beside the pass, link a person to a device. A request answered at its first try writes no
// line, so the log doesn't date each push.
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
	"math"
	"net/http"
	"net/url"
	"sync"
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
	// ErrOptions is options no client takes: a URL that isn't an absolute http or https URL, or a time limit, a
	// count of tries or a wait below zero.
	ErrOptions Error = "pushclient: options out of range"
	// ErrFields is fields that don't make a JSON object.
	ErrFields Error = "pushclient: fields that make no JSON"
	// ErrRefused is a request the relay, or something in front of it, answered with a status that sending it again
	// won't change: a refusal of the request, a path it doesn't serve, or a redirect, which the client never follows.
	ErrRefused Error = "pushclient: the push relay refused the request"
	// ErrNoAnswer is a request the relay didn't answer at any try: it was out of reach, a try's time limit passed, or
	// it said to come back later.
	ErrNoAnswer Error = "pushclient: no answer from the push relay"
)

// The time limit, tries and wait a client keeps to when Options don't say.
const (
	// DefaultTimeout is how long one try waits for its answer.
	DefaultTimeout = 15 * time.Second
	// DefaultTries is how many times a client posts one request at most.
	DefaultTries = 3
	// DefaultWait is how long a client waits before it tries a request again the first time.
	DefaultWait = time.Second
)

// drainLimit is how much of a body the client reads past what it needs before it closes it, so the connection can
// carry the next request.
const drainLimit = 4096

// errTimedOut is the cause a try's context ends with when its time limit passes.
const errTimedOut Error = "pushclient: timed out"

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
	// Keep Tries time limits and the waits between them within the time the relay remembers a request's ID.
	Tries int
	// Wait is how long the client waits, on Clock, before it tries a request again the first time; each wait after
	// is twice the one before. Zero means DefaultWait.
	Wait time.Duration
	// Clock is the time requests are stamped with and the client waits by; nil means the system's.
	Clock Clock
	// Random is where request IDs come from; nil means crypto/rand.
	Random io.Reader
	// Transport carries the client's requests; nil means http.DefaultTransport.
	Transport http.RoundTripper
	// Log takes a line for each thing the client does that its operator may want to know; nil means none. A line
	// holds counts, statuses, waits and fixed words only. The client calls it from each goroutine that sends, so it
	// must be safe for concurrent use.
	Log func(line string)
}

// Client sends requests to one push relay. Make one with New. Several goroutines may send through it at once.
type Client struct {
	url      string
	key      pushenv.ServerKey
	envelope pushenv.Envelope
	timeout  time.Duration
	tries    int
	wait     time.Duration
	clock    Clock
	http     *http.Client
	log      func(line string)

	randomLock sync.Mutex
	random     io.Reader
}

// New makes a client of the relay opts name. It returns ErrOptions for a URL it can't post to, or a time limit, a
// count of tries or a wait below zero, and pushenv.ErrLabels for a label left empty.
func New(opts Options) (*Client, error) {
	target, err := url.Parse(opts.URL)
	if err != nil || !target.IsAbs() || target.Host == "" || (target.Scheme != "http" && target.Scheme != "https") ||
		opts.Timeout < 0 || opts.Tries < 0 || opts.Wait < 0 {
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
	if opts.Wait == 0 {
		opts.Wait = DefaultWait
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
		wait: opts.Wait, clock: opts.Clock, random: opts.Random, log: opts.Log, http: &http.Client{
			Transport:     opts.Transport,
			CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}}, nil
}

// Send sends a request of op with fields, and returns the JSON of the relay's answer to it. The client sets "id",
// "ts" and "op" over any field of the same name: a fresh request ID, the clock's time at each try in whole seconds
// since 1970, and op.
//
// A try the relay doesn't answer, because it's out of reach, the try's time limit passes, or it answers 408, 429 or
// any 5xx status, is tried again, up to the client's count of tries. Anything else ends the request at once:
//   - ErrFields or pushenv.ErrTooLarge for fields that make no JSON, or more than the format holds; nothing is sent;
//   - ErrRefused for any other status but 200;
//   - pushenv.ErrAnswer for a body that isn't the answer sealed for this request;
//   - ctx's error once ctx ends.
//
// After the last try, it returns ErrNoAnswer.
func (c *Client) Send(ctx context.Context, op string, fields map[string]any) ([]byte, error) {
	id, err := c.newRequestID()
	if err != nil {
		c.logf("pushclient: sent nothing (no request ID)")
		return nil, err
	}
	wait := c.wait
	for try := 1; ; try++ {
		answer, failure, err := c.try(ctx, op, fields, id)
		if failure == "" {
			c.logEnd(try, err)
			return answer, err
		}
		if try == c.tries {
			c.logf("pushclient: no answer at try %d of %d (%s)", try, c.tries, failure)
			return nil, fmt.Errorf("%w at try %d of %d: %s", ErrNoAnswer, try, c.tries, failure)
		}
		wake := c.clock.After(wait)
		c.logf("pushclient: try %d of %d had no answer (%s); trying again in %v", try, c.tries, failure, wait)
		select {
		case <-wake:
		case <-ctx.Done():
			c.logf("pushclient: stopped after try %d of %d (its context ended)", try, c.tries)
			return nil, ctx.Err()
		}
		if wait <= math.MaxInt64/2 {
			wait *= 2
		}
	}
}

// logEnd logs how a request ended at try, but for an answer at its first try.
func (c *Client) logEnd(try int, err error) {
	var refused refusal
	switch {
	case err == nil && try == 1:
	case err == nil:
		c.logf("pushclient: answered at try %d of %d", try, c.tries)
	case errors.As(err, &refused):
		c.logf("pushclient: refused at try %d of %d (status %d)", try, c.tries, refused.status)
	case errors.Is(err, pushenv.ErrAnswer):
		c.logf("pushclient: an answer that doesn't open, at try %d of %d", try, c.tries)
	case errors.Is(err, ErrFields):
		c.logf("pushclient: sent nothing (fields that make no JSON)")
	case errors.Is(err, pushenv.ErrTooLarge):
		c.logf("pushclient: sent nothing (a request longer than the format holds)")
	case errors.Is(err, pushenv.ErrServerKey):
		c.logf("pushclient: sent nothing (a relay key no request seals to)")
	case errors.Is(err, context.Canceled) || errors.Is(err, context.DeadlineExceeded):
		c.logf("pushclient: stopped at try %d of %d (its context ended)", try, c.tries)
	default:
		c.logf("pushclient: failed at try %d of %d", try, c.tries)
	}
}

// logf writes a line to the client's log, if it has one. Its callers give it counts, statuses, waits and fixed words
// only.
func (c *Client) logf(format string, values ...any) {
	if c.log != nil {
		c.log(fmt.Sprintf(format, values...))
	}
}

// newRequestID reads a fresh request ID from the client's randomness, which one goroutine reads at a time.
func (c *Client) newRequestID() (pushenv.RequestID, error) {
	c.randomLock.Lock()
	defer c.randomLock.Unlock()
	return pushenv.NewRequestID(c.random)
}

// try posts the request once, stamped now, and opens its answer. When a try again may bring an answer, failure says
// in a few words why this one had none; otherwise the request ends here, with the answer or err.
func (c *Client) try(ctx context.Context, op string, fields map[string]any, id pushenv.RequestID) (
	answer []byte, failure string, err error) {
	text, err := c.compose(op, fields, id)
	if err != nil {
		return nil, "", err
	}
	sealed, err := c.envelope.Seal(text, id, c.key)
	if err != nil {
		return nil, "", err
	}
	limited, stop := c.limited(ctx)
	defer stop()
	request, err := http.NewRequestWithContext(limited, http.MethodPost, c.url, bytes.NewReader(sealed.Body))
	if err != nil {
		return nil, "", ErrOptions
	}
	request.Header.Set("Content-Type", "application/octet-stream")
	response, err := c.http.Do(request)
	if err != nil {
		failure, err := unanswered(ctx, limited, "connection failed")
		return nil, failure, err
	}
	defer func() {
		_, _ = io.Copy(io.Discard, io.LimitReader(response.Body, drainLimit))
		_ = response.Body.Close()
	}()
	switch status := response.StatusCode; {
	case status == http.StatusOK:
	case status == http.StatusRequestTimeout || status == http.StatusTooManyRequests || status >= 500:
		return nil, fmt.Sprintf("status %d", status), nil
	default:
		return nil, "", refusal{status}
	}
	body, err := io.ReadAll(io.LimitReader(response.Body, pushenv.AnswerSize+1))
	if err != nil {
		failure, err := unanswered(ctx, limited, "connection failed")
		return nil, failure, err
	}
	answer, err = sealed.OpenAnswer(body)
	return answer, "", err
}

// compose is the request's JSON: fields, with the request's ID, the clock's time and op over any of the same name.
func (c *Client) compose(op string, fields map[string]any, id pushenv.RequestID) ([]byte, error) {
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
	return text, nil
}

// refusal is a status the relay, or something in front of it, refused a request with. It is ErrRefused.
type refusal struct {
	status int
}

// Error renders the refusal with its status.
func (r refusal) Error() string {
	return fmt.Sprintf("%v: status %d", ErrRefused, r.status)
}

// Is reports whether target is ErrRefused.
func (r refusal) Is(target error) bool {
	return target == ErrRefused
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

// unanswered is why a try that failed on the way had no answer: ctx's error when ctx ended, which ends the request,
// or, for a try again, "timed out" when the try's time limit passed, and otherwise what failed.
func unanswered(ctx, limited context.Context, what string) (string, error) {
	switch {
	case ctx.Err() != nil:
		return "", ctx.Err()
	case errors.Is(context.Cause(limited), errTimedOut):
		return "timed out", nil
	}
	return what, nil
}
