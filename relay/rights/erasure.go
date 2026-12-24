package rights

import (
	"crypto/ed25519"
	"fmt"
	"time"

	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// The problems Verify finds in an erasure order. Each is a strict.Problem that says what an order must be, never what
// it was: Verify returns WrongSignature and OutsideWindow as they are, and the others, with strict's own, in a
// strict.Errors, each at the path of the value that breaks the rule. A server answers each as a refusal, and may log
// which it was.
const (
	// WrongSignature is an order whose signature isn't 128 lowercase hex digits, or isn't the rights system's
	// signature of the order for this receiver: one signed by another key or for another receiver, or changed since
	// it was signed.
	WrongSignature strict.Problem = "not signed by the rights system's key for this receiver"
	// OutsideWindow is an order dated further from the time of the check than the window, before or after it.
	OutsideWindow strict.Problem = "an order dated outside the window"
	// NoValue is a key an order must give that it leaves out or gives as null: its id, its key and its at.
	NoValue strict.Problem = "no value"
	// BadOrderID is an order's ID that isn't 1 to 128 ASCII letters, digits, and - _ . or :.
	BadOrderID strict.Problem = "not an order's ID: 1 to 128 ASCII letters, digits, and - _ . or :"
)

// ErrErasureOptions is ErasureOptions NewErasures refuses. The error it wraps says which.
const ErrErasureOptions Error = "rights: erasure options refused"

// orderLine is the line that begins what a rights system signs for each erasure order, so no signature its key makes
// for anything else passes for an order's.
const orderLine = "rights erasure order v1\n"

// defaultWindow is how far from the time of the check an order's date may be when ErasureOptions give no window.
const defaultWindow = 5 * time.Minute

// ErasureOptions say whose erasure orders an Erasures takes, and for whom.
type ErasureOptions struct {
	// Key is the public half of the outside rights system's Ed25519 key, which signs its orders: 32 bytes. It's no
	// secret, but whoever could swap it could order any key's data erased, so the program reads it from a file only
	// its owner may write, as package keyfile reads every key.
	Key ed25519.PublicKey
	// Receiver is the name the operator gives the rights system for this relay: 1 to 128 printable ASCII characters
	// and no space, such as the relay's link. The system signs each order for one receiver, so an order meant for
	// another relay it serves is refused here.
	Receiver string
	// Window is how far from the time of the check an order's date may be, before or after it; zero for 5 minutes.
	Window time.Duration
}

// Erasures takes the erasure orders an outside rights system sends a relay's operator, as when a person asks the
// operator, through that system, to erase what it holds of their key. The system signs each order with its Ed25519
// key, for this relay: it signs the line "rights erasure order v1", then the receiver's name on a line of its own,
// then the order's bytes as it sends them, and sends the signature beside the order as 128 lowercase hex digits. The
// order is one JSON object, {"id", "key", "at"}: its ID, which names the erasure, the key whose data it erases, as 64
// lowercase hex digits, and when the system ordered it, in seconds since 1970.
//
// Verify checks an order's signature before it reads the order, so only what the system's key signed is read. It
// keeps nothing, so it takes an order again within its window: the order's ID names the erasure, so a caller that
// carries one out twice changes nothing more. Its zero value takes no order.
type Erasures struct {
	key      ed25519.PublicKey
	receiver string
	window   time.Duration
}

// Erasure is an order to erase what a relay's operator holds of a key, as Verify took it.
type Erasure struct {
	// ID names the order, as the rights system gave it: 1 to 128 ASCII letters, digits, and - _ . or :.
	ID string
	// Key is the key whose data the order erases, as 64 lowercase hex digits.
	Key string
	// At is when the rights system ordered the erasure, to the second, in UTC.
	At time.Time
}

// NewErasures makes an Erasures that takes the orders o's key signs for o's receiver, keeping its own copy of the key.
// It returns ErrErasureOptions for a key that isn't 32 bytes, a receiver that isn't 1 to 128 printable ASCII
// characters with no space, and a window below zero.
func NewErasures(o ErasureOptions) (Erasures, error) {
	problem := ""
	switch {
	case len(o.Key) != ed25519.PublicKeySize:
		problem = "a key that isn't an Ed25519 public key's 32 bytes"
	case !isReceiver(o.Receiver):
		problem = "a receiver that isn't 1 to 128 printable ASCII characters with no space"
	case o.Window < 0:
		problem = "a window below zero"
	}
	if problem != "" {
		return Erasures{}, fmt.Errorf("%w: %s", ErrErasureOptions, problem)
	}
	window := o.Window
	if window == 0 {
		window = defaultWindow
	}
	return Erasures{key: append(ed25519.PublicKey(nil), o.Key...), receiver: o.Receiver, window: window}, nil
}

// Verify takes order, the bytes the rights system sent, as an erasure order, when signature is its key's signature
// of the order for this receiver, as Erasures says, and the order is dated within the window of now. It returns
// WrongSignature for an order its key didn't sign for this receiver, and reads nothing of it; a strict.Errors for a
// signed order that isn't one: not one JSON object of an id, a key and an at, each given once and of its shape; and
// OutsideWindow for one dated further from now than the window, before or after.
func (e Erasures) Verify(order []byte, signature string, now time.Time) (Erasure, error) {
	signed, isHex := lowercaseHex(signature, ed25519.SignatureSize)
	if !isHex || len(e.key) != ed25519.PublicKeySize || !ed25519.Verify(e.key, e.message(order), signed) {
		return Erasure{}, WrongSignature
	}
	var wire wireOrder
	if err := strict.Decode(order, &wire); err != nil {
		return Erasure{}, err
	}
	var refusals strict.Collector
	wire.check(&refusals)
	if err := refusals.Err(); err != nil {
		return Erasure{}, err
	}
	at := time.Unix(*wire.At, 0).UTC()
	if at.Before(now.Add(-e.window)) || at.After(now.Add(e.window)) {
		return Erasure{}, OutsideWindow
	}
	return Erasure{ID: *wire.ID, Key: *wire.Key, At: at}, nil
}

// message is what the rights system signs for order: the order line, the receiver's name and a line break, and the
// order.
func (e Erasures) message(order []byte) []byte {
	message := make([]byte, 0, len(orderLine)+len(e.receiver)+1+len(order))
	message = append(message, orderLine...)
	message = append(message, e.receiver...)
	message = append(message, '\n')
	return append(message, order...)
}

// wireOrder is an erasure order as its JSON holds it: a key left out, or given as null, stays nil.
type wireOrder struct {
	ID  *string `json:"id"`
	Key *string `json:"key"`
	At  *int64  `json:"at"`
}

// check refuses what the order breaks, at each value's path.
func (w wireOrder) check(refusals *strict.Collector) {
	switch {
	case w.ID == nil:
		refusals.Refuse("$.id", NoValue)
	case !isPlainName(*w.ID):
		refusals.Refuse("$.id", BadOrderID)
	}
	switch {
	case w.Key == nil:
		refusals.Refuse("$.key", NoValue)
	case !isKey(*w.Key):
		refusals.Refuse("$.key", nostr.NotLowercaseHex)
	}
	if w.At == nil {
		refusals.Refuse("$.at", NoValue)
	}
}

// isReceiver reports whether text is a receiver's name: 1 to 128 printable ASCII characters, none of them a space.
func isReceiver(text string) bool {
	if len(text) == 0 || len(text) > 128 {
		return false
	}
	for _, c := range []byte(text) {
		if c <= ' ' || c > '~' {
			return false
		}
	}
	return true
}
