package contract

import (
	"context"
	"time"
)

// Classifier checks a blob for content no server may serve, such as abuse imagery, usually by asking an outside
// service. The server keeps a blob pending, and serves it to no one, until a classifier finds it clean. Its
// implementation reads the blob's bytes from the store it was made with, by the blob's hash.
type Classifier interface {
	// Check returns the classifier's verdict on blob. It returns an error when it reached none, as when the service
	// is down or ctx ends first; the blob then stays pending, and the server asks again later. A verdict of
	// SafetyPending says the same without an error: the service hasn't decided yet.
	Check(ctx context.Context, blob BlobRef) (SafetyVerdict, error)
}

// BlobRef names a blob a server holds, by the SHA-256 of its bytes, with what it is and how big it is.
type BlobRef struct {
	// Hash is the SHA-256 of the blob's bytes, as 64 lowercase hex digits: its address on the server.
	Hash string
	// Type is the blob's media type, as the server sniffed it from its bytes, such as "image/jpeg".
	Type string
	// Size is the blob's length in bytes.
	Size int64
}

// SafetyVerdict is what a classifier found in a blob: the state the blob moves to, and the classifier's label for
// what it found.
type SafetyVerdict struct {
	// State is the state the blob moves to.
	State SafetyState
	// Label names what the classifier found, as a reason ID ("nudity"), which a ticket about the blob carries; empty
	// when it found nothing.
	Label string
}

// SafetyState is where a blob stands in its safety check. It starts pending; a verdict moves it to clean, flagged
// or blocked, and a moderator moves a flagged one to clean or blocked.
type SafetyState int

const (
	// SafetyPending is a blob no verdict has cleared yet, which the server serves to no one. It is the zero
	// SafetyState, so a verdict that leaves State unset never clears a blob.
	SafetyPending SafetyState = iota
	// SafetyClean is a blob the server may serve.
	SafetyClean
	// SafetyFlagged is a blob a moderator must look at: the server quarantines it and drafts a ticket.
	SafetyFlagged
	// SafetyBlocked is a blob no one may see again: the server bans its hash and opens a ticket.
	SafetyBlocked
)

// String names the state in lower case, as logs and files write it: "pending", "clean", "flagged" or "blocked",
// and "unknown" for a value that is none of these.
func (s SafetyState) String() string {
	switch s {
	case SafetyPending:
		return "pending"
	case SafetyClean:
		return "clean"
	case SafetyFlagged:
		return "flagged"
	case SafetyBlocked:
		return "blocked"
	}
	return "unknown"
}

// CachePurger drops the copies a cache in front of a server keeps of some of its URLs, as when a blob is taken down.
type CachePurger interface {
	// Purge drops every copy of urls, or returns an error; then the caller tries again, which is safe: purging a URL
	// that no cache holds, or one purged before, is no error.
	Purge(ctx context.Context, urls []string) error
}

// PushProvider delivers pushes to devices for the apps a push relay serves: Apple's push service, or another
// provider behind an adapter of its own.
type PushProvider interface {
	// Send hands n to the provider and returns its answer. It returns an error only when it got no answer, as when
	// the network fails or ctx ends first, so the caller may try again.
	Send(ctx context.Context, n Notification) (PushResult, error)
}

// Notification is one push to one device, as a provider takes it: where it goes, how the provider treats it, and its
// payload. A push says only that something is waiting; it carries no message's content.
type Notification struct {
	// Device is the provider's address for the device: the token the app registered. It is the device's secret: log
	// it never, and only redacted.
	Device string
	// Topic is what the provider delivers the push to on the device: the app, or the app's channel for waking it.
	Topic string
	// Type is the provider's kind of push, such as "alert" or "voip", which an adapter passes on as it is.
	Type string
	// Priority is how soon the provider delivers the push: 10 at once, 5 when it saves the device power, and 1
	// whenever, as Apple's push service numbers it; an adapter for another provider maps it to its own.
	Priority int
	// CollapseID lets a newer push with the same ID replace this one while it waits; empty for none.
	CollapseID string
	// Expiration is when the provider stops trying to deliver the push; the zero time to try once, at once, and keep
	// nothing.
	Expiration time.Time
	// Payload is the push's body: the JSON the device receives.
	Payload []byte
}

// PushResult is a provider's answer to a push.
type PushResult struct {
	// Outcome is what the provider did with the push.
	Outcome PushOutcome
	// Reason is the provider's word for why it didn't accept the push, such as "BadDeviceToken", which a log may
	// carry; empty when it accepted it.
	Reason string
	// RetryAfter is how long the provider asks the sender to wait before it tries again, with PushRetryLater; 0 for
	// no word on it.
	RetryAfter time.Duration
}

// PushOutcome is what a provider did with a push.
type PushOutcome int

const (
	// PushAccepted is a push the provider took to deliver.
	PushAccepted PushOutcome = iota + 1
	// PushDeviceGone is a device the provider no longer delivers to: the sender forgets its address.
	PushDeviceGone
	// PushRefused is a push the provider refused as it is: the sender doesn't send it again.
	PushRefused
	// PushRetryLater is a push the provider didn't take now: the sender tries again later, after RetryAfter when it
	// gives one.
	PushRetryLater
)

// String names the outcome in lower case, as logs write it: "accepted", "device-gone", "refused" or "retry-later",
// and "unknown" for a value that is none of these, the zero PushOutcome included.
func (o PushOutcome) String() string {
	switch o {
	case PushAccepted:
		return "accepted"
	case PushDeviceGone:
		return "device-gone"
	case PushRefused:
		return "refused"
	case PushRetryLater:
		return "retry-later"
	}
	return "unknown"
}

// Step is one step of a plan, such as deleting an event or purging a URL, which an executor runs in its turn and
// records once it's done. A step is idempotent: the executor runs it again after a crash, or after an error, and a
// second run of a step already done changes nothing and succeeds.
type Step interface {
	// Name names the step in its plan, as the executor records it: the same on every run, and unique in the plan.
	Name() string
	// Run does the step, or returns an error, as when ctx ends first; then the executor runs it again later.
	Run(ctx context.Context) error
}
