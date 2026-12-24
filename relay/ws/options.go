package ws

import "time"

// DefaultCloseWait is how long a connection waits, when no Options say otherwise, to send a close frame it starts
// itself: answering the peer's close, or failing on a frame it refuses.
const DefaultCloseWait = 5 * time.Second

// Options are what a connection needs from its caller, as Accept and Dial take them.
type Options struct {
	// MaxMessage is the largest message the connection reads, in bytes, once its frames are joined; a longer one
	// closes it with MessageTooBig before its payload is read. It has no default: it is the max_message_length a
	// relay publishes, so it comes from the one place that publishes it. Accept and Dial refuse zero or less.
	MaxMessage int64
	// CloseWait is how long the connection waits to send a close frame it starts itself, answering the peer's close
	// or failing on a frame it refuses, before it drops the connection without one. Zero means DefaultCloseWait.
	CloseWait time.Duration
	// Clock times the connection's close waits and the deadlines its caller passes to Ping and Close; Read and
	// Write wait on the network with no deadline. Nil means the system clock.
	Clock Clock
}

// Clock is the time a connection waits on.
type Clock interface {
	// Now is the clock's time.
	Now() time.Time
	// After returns a channel that receives the clock's time once d has passed.
	After(d time.Duration) <-chan time.Time
}

// systemClock is the computer's own clock.
type systemClock struct{}

func (systemClock) Now() time.Time                         { return time.Now() }
func (systemClock) After(d time.Duration) <-chan time.Time { return time.After(d) }

// withDefaults gives zero options their defaults, and refuses options no connection may have.
func (o Options) withDefaults() (Options, error) {
	if o.MaxMessage <= 0 {
		return o, ErrNoMessageLimit
	}
	if o.CloseWait <= 0 {
		o.CloseWait = DefaultCloseWait
	}
	if o.Clock == nil {
		o.Clock = systemClock{}
	}
	return o, nil
}
