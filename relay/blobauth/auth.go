package blobauth

import (
	"encoding/base64"
	"fmt"
	"math"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/replay"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Kind is BUD-11's kind for an authorization a blob server takes.
const Kind nostr.Kind = 24242

// Verb is what an authorization lets a server do, as its t tag names it. Check takes these alone, and refuses
// another with WrongVerb.
type Verb string

// BUD-11's verbs.
const (
	// VerbGet fetches a blob.
	VerbGet Verb = "get"
	// VerbUpload stores a blob.
	VerbUpload Verb = "upload"
	// VerbMedia stores a blob the server may change first, such as a photo it makes smaller (BUD-05).
	VerbMedia Verb = "media"
	// VerbList lists the blobs a key owns; it names no blob.
	VerbList Verb = "list"
	// VerbDelete deletes a blob, or the asker's claim on it.
	VerbDelete Verb = "delete"
)

// storesBlob reports whether verb is one Check knows, and if so whether a request of it stores a blob, which the
// Uploaders decide. Each verb is in one case or the other, so none stores a blob without them.
func storesBlob(verb Verb) (stores, known bool) {
	switch verb {
	case VerbUpload, VerbMedia:
		return true, true
	case VerbGet, VerbList, VerbDelete:
		return false, true
	}
	return false, false
}

// The problems Check and Accept find, beside the header's (httpauth's NoCredential, NotBase64 and NotAnEvent) and the
// event's own (nostr's BadExpiration, WrongID and BadSignature). A server answers each with 401 Unauthorized, but
// NotAnUploader with 403 Forbidden, and may log which it was: none holds a value from the request.
const (
	// WrongKind is an event of another kind than 24242.
	WrongKind strict.Problem = "authorization isn't kind 24242"
	// WrongVerb is an event with no t tag, more than one, or one that isn't the request's verb exactly, or a request
	// whose verb isn't one of this package's.
	WrongVerb strict.Problem = "authorization names another verb"
	// WrongBlob is an event none of whose x tags is the hash of the blob the request names, or a request that names
	// no blob when its verb isn't VerbList. A get's event may have no x tags, and then covers every blob.
	WrongBlob strict.Problem = "authorization names another blob"
	// WrongServer is an event with server tags none of which names this server.
	WrongServer strict.Problem = "authorization names other servers"
	// NoExpiration is an event with no expiration tag.
	NoExpiration strict.Problem = "authorization has no expiration"
	// Expired is an event whose expiration isn't after the time of the check.
	Expired strict.Problem = "authorization has expired"
	// ExpiresTooLate is an event whose expiration is further after the time of the check than the server's MaxLife
	// and ClockAhead together.
	ExpiresTooLate strict.Problem = "authorization expires too late"
	// CreatedAhead is an event whose created_at is further after the time of the check than the server's ClockAhead.
	CreatedAhead strict.Problem = "authorization's created_at is ahead"
	// NotAnUploader is a request that stores a blob, an upload or media, whose key the server's Uploaders don't let
	// upload. A server answers it with 403 Forbidden.
	NotAnUploader strict.Problem = "key may not upload"
	// Replayed is an authorization the server has accepted before, for the same blob when the request names one, and
	// that hasn't expired.
	Replayed strict.Problem = "authorization was used before"
)

// Error is a refusal of this package's own.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrConfig is a config New refuses. The error it wraps says what's wrong with it.
const ErrConfig Error = "blobauth: config refused"

// Config is what a server takes authorizations for.
type Config struct {
	// Servers are the server's own names, as a server tag names a server: its domains, such as
	// "media.example.com", in any case, with no scheme, port or path. An authorization with server tags must name
	// one of them. It needs at least one.
	Servers []string
	// MaxLife is the most an authorization's expiration may be after the time of the check, beside ClockAhead, so
	// none a client signs lasts long, and none Accept remembers stays longer: above zero. Give it at least the life
	// the server's clients give their authorizations, from their created_at, or one checked as soon as it's signed is
	// refused.
	MaxLife time.Duration
	// ClockAhead is how far a client's clock may run ahead of the server's: an authorization's created_at may be that
	// far after the time of the check, and its expiration that much more than MaxLife after it. A client dates its
	// authorization by its own clock, so with zero, as BUD-11 asks, one that runs ahead at all is refused. Not below
	// zero.
	ClockAhead time.Duration
	// MaxRemembered is the most authorizations Accept remembers at once, each until it expires, and one that names
	// several blobs once for each blob it was accepted for. When it holds that many, Accept forgets the one that
	// expires soonest to take another, and that one could be replayed until it expires: so a server gives it room for
	// every request it acts on within MaxLife and ClockAhead together, the longest one is remembered, its uploads and
	// deletions. Zero keeps DefaultMaxRemembered.
	MaxRemembered int
	// Uploaders decides which keys may upload: Anyone, an Allowlist or RelayKnown. It's needed.
	Uploaders Uploaders
}

// DefaultMaxRemembered is the most authorizations Accept remembers at once when the config doesn't say: some
// megabytes of IDs.
const DefaultMaxRemembered = 1 << 16

// Request is what a request does, which its authorization must name.
type Request struct {
	// Verb is what the request does, such as VerbUpload for an upload.
	Verb Verb
	// Hash is the SHA-256 of the blob the request names, as 64 lowercase hex digits: its address in the request's
	// path, or the hash the client gives for an upload. It's empty when the request names no blob, as a list.
	Hash string
}

// Auth checks the authorizations a server takes, by its config, on its clock, and remembers those it accepts until
// they expire. Several goroutines may use it at once.
type Auth struct {
	servers    []string
	maxLife    time.Duration
	clockAhead time.Duration
	uploaders  Uploaders
	now        func() time.Time
	accepted   *replay.Memory[use] // the uses of the authorizations Accept took, each until it expires
}

// use is one use of an authorization a server accepted: its ID, and the blob the request it was accepted for names,
// empty for a request that names none, such as a list. An authorization that names several blobs has a use for each.
type use struct {
	id   string
	blob string
}

// New makes the check for config on the clock now. It refuses a config with no servers, a server name that isn't a
// domain (letters, digits, hyphens and dots alone), a MaxLife that isn't above zero, a ClockAhead below zero or that
// with MaxLife passes the longest time.Duration, a MaxRemembered below zero, or no Uploaders.
func New(config Config, now func() time.Time) (*Auth, error) {
	if len(config.Servers) == 0 {
		return nil, fmt.Errorf("%w: no servers", ErrConfig)
	}
	servers := make([]string, 0, len(config.Servers))
	for index, name := range config.Servers {
		name = asciiLower(name)
		if !isDomain(name) {
			return nil, fmt.Errorf("%w: server %d isn't a domain", ErrConfig, index)
		}
		servers = append(servers, name)
	}
	switch {
	case config.MaxLife <= 0:
		return nil, fmt.Errorf("%w: a MaxLife that isn't above zero", ErrConfig)
	case config.ClockAhead < 0:
		return nil, fmt.Errorf("%w: a ClockAhead below zero", ErrConfig)
	case config.ClockAhead > math.MaxInt64-config.MaxLife:
		return nil, fmt.Errorf("%w: a MaxLife and ClockAhead past the longest duration", ErrConfig)
	}
	remembered := config.MaxRemembered
	switch {
	case remembered < 0:
		return nil, fmt.Errorf("%w: a MaxRemembered below zero", ErrConfig)
	case remembered == 0:
		remembered = DefaultMaxRemembered
	}
	if config.Uploaders == nil {
		return nil, fmt.Errorf("%w: no Uploaders", ErrConfig)
	}
	return &Auth{
		servers:    servers,
		maxLife:    config.MaxLife,
		clockAhead: config.ClockAhead,
		uploaders:  config.Uploaders,
		now:        now,
		accepted:   replay.New[use](remembered),
	}, nil
}

// Check reads header, the value of a request's Authorization header, as an authorization for request, checked now, and
// returns its event when it passes, so the caller knows the key that asks: the event's PubKey. It reads the header as
// httpauth.ReadEvent does, with the event in base64url, as BUD-11 writes it, or in base64, as clients written before it
// do: in either alphabet, with or without its padding. Then it checks that the event is kind 24242; that request.Verb
// is one of this package's, and the event has one t tag, exactly it; an x tag that is exactly request.Hash, when the
// request names a blob, but for a get with no x tags; a server tag that names this server, when it has any, compared
// in ASCII without case; one expiration tag, after now and no more than MaxLife and ClockAhead after it; a created_at
// no more than ClockAhead after now; that its ID and signature verify; for a request that stores a blob, an upload or
// media, that the Uploaders let its key upload; and that Accept hasn't accepted it before, for the same blob when
// request names one. It returns the first problem it finds. The signature comes after every check of the event's
// values, since checking it costs far more than they do, and the Uploaders are asked only of a key it proves.
//
// It remembers nothing, so it suits a request that only asks whether the server would take another, such as an upload's
// preflight (BUD-06).
func (a *Auth) Check(header string, request Request) (nostr.Event, error) {
	now := a.now()
	event, _, err := a.verify(header, request, now)
	if err != nil {
		return nostr.Event{}, err
	}
	if a.accepted.Has(use{id: event.ID, blob: request.Hash}, now) {
		return nostr.Event{}, Replayed
	}
	return event, nil
}

// Accept checks header for request as Check does, then remembers the authorization until it expires, with the blob
// request names, so no copy of it passes again for that blob: a request that acts on a blob, such as an upload or a
// deletion, is accepted with it once, and an authorization that names several blobs, as BUD-11 lets one, once for
// each of them. It returns Replayed for one it accepted before. Of requests that carry one authorization for one
// blob at once, one passes.
//
// A server calls it last, once it has decided to act: Check first, then its own decision, such as whether the key
// owns the blob it would delete or whether the quota takes the upload, then Accept, for a request it carries out. So
// only requests that act are remembered, and a request the server refuses can come again with its authorization.
// When the memory holds MaxRemembered authorizations that haven't expired, Accept forgets the one that expires
// soonest to take the new one: that one could pass again for the rest of its life, but no request is refused for
// want of room.
func (a *Auth) Accept(header string, request Request) (nostr.Event, error) {
	now := a.now()
	event, expires, err := a.verify(header, request, now)
	if err != nil {
		return nostr.Event{}, err
	}
	if !a.accepted.Take(use{id: event.ID, blob: request.Hash}, expires, now) {
		return nostr.Event{}, Replayed
	}
	return event, nil
}

// verify reads header and runs every check Check runs but the memory's, at now, and returns the event and when it
// expires. It asks the Uploaders last, once the signature proves the key is the asker's.
func (a *Auth) verify(header string, request Request, now time.Time) (nostr.Event, time.Time, error) {
	event, err := httpauth.ReadEvent(header,
		base64.RawURLEncoding, base64.URLEncoding, base64.StdEncoding, base64.RawStdEncoding)
	if err != nil {
		return nostr.Event{}, time.Time{}, err
	}
	expires, err := a.check(event, request, now)
	if err != nil {
		return nostr.Event{}, time.Time{}, err
	}
	if err := event.Verify(); err != nil {
		return nostr.Event{}, time.Time{}, err
	}
	if stores, _ := storesBlob(request.Verb); stores && !a.uploaders.MayUpload(event.PubKey, now) {
		return nostr.Event{}, time.Time{}, NotAnUploader
	}
	return event, expires, nil
}

// check runs every check of an authorization's event's values at now, and returns when it expires.
func (a *Auth) check(event nostr.Event, request Request, now time.Time) (time.Time, error) {
	_, known := storesBlob(request.Verb)
	switch {
	case event.Kind != Kind:
		return time.Time{}, WrongKind
	case !known || !isOnly(event.TagValues("t"), string(request.Verb)):
		return time.Time{}, WrongVerb
	case !namesBlob(event, request):
		return time.Time{}, WrongBlob
	case !a.namesServer(event):
		return time.Time{}, WrongServer
	}
	expiration, found, err := event.Expiration()
	switch {
	case err != nil:
		return time.Time{}, err
	case !found:
		return time.Time{}, NoExpiration
	}
	expires := time.Unix(expiration, 0)
	// Sub saturates, so a date far ahead compares as far ahead, however long MaxLife is.
	untilExpiry := expires.Sub(now)
	switch {
	case untilExpiry <= 0:
		return time.Time{}, Expired
	case untilExpiry > a.maxLife+a.clockAhead:
		return time.Time{}, ExpiresTooLate
	case time.Unix(event.CreatedAt, 0).After(now.Add(a.clockAhead)):
		return time.Time{}, CreatedAhead
	}
	return expires, nil
}

// namesBlob reports whether the event names the blob the request does, among its x tags, or for VerbGet has none,
// as BUD-11 lets a get cover every blob; a request that names no blob passes only for VerbList.
func namesBlob(event nostr.Event, request Request) bool {
	if request.Hash == "" {
		return request.Verb == VerbList
	}
	named := event.TagValues("x")
	if request.Verb == VerbGet && len(named) == 0 {
		return true
	}
	return slices.Contains(named, request.Hash)
}

// namesServer reports whether the event has no server tags, or one that names one of the server's names.
func (a *Auth) namesServer(event nostr.Event) bool {
	named := event.TagValues("server")
	if len(named) == 0 {
		return true
	}
	return slices.ContainsFunc(named, func(name string) bool { return slices.Contains(a.servers, asciiLower(name)) })
}

// isOnly reports whether values holds one value, want.
func isOnly(values []string, want string) bool {
	return len(values) == 1 && values[0] == want
}

// asciiLower lowers text's ASCII capitals and leaves every other byte as it is. A domain is compared without case in
// ASCII alone, so a letter Unicode lowers to an ASCII one, such as the capital I with a dot, makes another name.
func asciiLower(text string) string {
	lowered := []byte(text)
	for index, c := range lowered {
		if 'A' <= c && c <= 'Z' {
			lowered[index] = c + ('a' - 'A')
		}
	}
	return string(lowered)
}

// isDomain reports whether name, lowered, is a domain as a server tag names one: lowercase letters, digits, hyphens
// and dots, and not empty.
func isDomain(name string) bool {
	if name == "" {
		return false
	}
	for _, c := range []byte(name) {
		if !('a' <= c && c <= 'z' || '0' <= c && c <= '9' || c == '-' || c == '.') {
			return false
		}
	}
	return true
}
