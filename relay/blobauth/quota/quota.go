// Package quota decides whether a blob server takes one more upload, by the allowances its operator gives: the bytes
// and blobs each key, each network and everyone may upload a day, the uploads each may have going at once, and the
// most bytes and blobs the server stores in all. A day's bytes and blobs are token buckets on package ratelimit: a
// day's worth at once, then refilled at that rate over the day. The quota holds no key or address in clear: a
// ratelimit.Keyer hashes each.
//
// It works on values, the clock it's given and the store's count of what it holds: no I/O and no logging.
//
// Level: molecule.
package quota

import (
	"fmt"
	"net/netip"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/ratelimit"
)

// Measure names what an allowance counts.
type Measure string

// What an upload spends.
const (
	// MeasureBytes is a scope's daily bytes, as Allowance.BytesPerDay gives them.
	MeasureBytes Measure = "bytes a day"
	// MeasureBlobs is a scope's daily blobs, as Allowance.BlobsPerDay gives them.
	MeasureBlobs Measure = "blobs a day"
	// MeasureAtOnce is the uploads a scope may have going at once.
	MeasureAtOnce Measure = "uploads at once"
	// MeasureStored is the bytes the server stores in all.
	MeasureStored Measure = "bytes stored"
	// MeasureStoredBlobs is the blobs the server stores in all.
	MeasureStoredBlobs Measure = "blobs stored"
)

// Allowance is what each ID of one scope may upload: ratelimit's ScopePublicKey for each uploader's key,
// ScopeNetwork64 for each home network and ScopeNetwork48 for each site's, as ratelimit.Networks counts them, or
// ScopeEveryone for every upload together. A zero field doesn't limit its measure.
type Allowance struct {
	Scope ratelimit.Scope
	// BytesPerDay is each one's daily bytes, as a bucket: a day's worth at once, then refilled at that rate, so up
	// to twice it in any 24 hours. A blob larger than this never passes.
	BytesPerDay int
	// BlobsPerDay is each one's daily blobs, as a bucket: a day's worth at once, then refilled at that rate, so up
	// to twice it in any 24 hours.
	BlobsPerDay int
	// AtOnce is the uploads each may have going at once.
	AtOnce int
}

// Config is a server's allowances, one for each scope, and the most it stores.
type Config struct {
	Allowances []Allowance
	// MaxStoredBytes is the most bytes the server stores in all; zero doesn't cap them.
	MaxStoredBytes int64
	// MaxStoredBlobs is the most blobs the server stores in all, whatever their size, as a server that keeps a record
	// of each in memory bounds them; zero doesn't cap them.
	MaxStoredBlobs int
	// MaxEntries is the most buckets of daily allowances the quota keeps at once, as ratelimit's Config gives it:
	// zero keeps ratelimit.DefaultMaxEntries. When it's full, the buckets fullest for their size go first.
	MaxEntries int
}

// Upload is one upload the quota is asked to take.
type Upload struct {
	// Key is the uploader's public key, from its authorization.
	Key string
	// From is the address the upload comes from, as the server's listener sees it, or its trusted proxy says.
	From netip.Addr
	// Bytes is the blob's size, as the request declares it before its bytes arrive, such as its Content-Length. Zero
	// is an empty blob. The quota counts this many bytes and no more, so the server reads no more of the body than
	// this: a body that ran past it would store bytes no allowance and no cap counted.
	Bytes int
}

// Refusal is an upload the quota doesn't take: the measure it would have passed, whose (the allowance's scope;
// empty for MeasureStored and MeasureStoredBlobs), and how long until it could pass. A server answers one with 429 Too
// Many Requests and RetryAfter, or for MeasureStored and MeasureStoredBlobs with 507 Insufficient Storage.
type Refusal struct {
	Measure Measure
	Scope   ratelimit.Scope
	// RetryAfter is how long until the day's allowances have room for the upload: ratelimit.Never for a blob
	// larger than a whole day's bytes, and zero where waiting alone doesn't make room (an upload going at once ends,
	// or a stored blob is deleted).
	RetryAfter time.Duration
}

// Error renders the refusal: what was refused and whose, never the key or the address.
func (r Refusal) Error() string {
	if r.Scope == "" {
		return "quota: " + string(r.Measure)
	}
	return "quota: " + string(r.Measure) + " for " + string(r.Scope)
}

// Error is a refusal of this package's own.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

const (
	// ErrConfig is a config New refuses. The error it wraps says what's wrong with it.
	ErrConfig Error = "quota: config refused"
	// ErrUpload is an upload Admit can't count: one with no key when a key's allowance is given, no valid address
	// when a network's is, or a size below zero.
	ErrUpload Error = "quota: an upload without its key, its address or its size"
)

// The classes of the quota's buckets, and the class it counts uploads at once under.
const (
	classBytes  ratelimit.Class = "blob-bytes"
	classBlobs  ratelimit.Class = "blobs"
	classAtOnce ratelimit.Class = "blob-uploads"
)

// day is the time a day's allowance refills over.
const day = 24 * time.Hour

// Stored is what a server's store holds, as the quota asks for it.
type Stored struct {
	// Bytes are the bytes of the blobs it holds.
	Bytes int64
	// Blobs are the blobs it holds.
	Blobs int
}

// Quota decides which uploads a server takes, by its config. Several goroutines may use it at once.
type Quota struct {
	allowances []Allowance
	maxStored  int64
	maxBlobs   int
	keyer      ratelimit.Keyer
	stored     func() Stored
	now        func() time.Time

	lock sync.Mutex
	// instant is the time of the upload Admit is deciding, read once, so the table's checks and its spending see
	// one time. The table reads it only while Admit holds the lock.
	instant  time.Time
	table    *ratelimit.Table
	running  map[ratelimit.Key]int // the uploads going now, for each scope's ID with an AtOnce
	reserved int64                 // the bytes of the uploads going now, which the store doesn't count yet
	going    int                   // the uploads going now, whose blobs the store doesn't count yet
}

// New makes a quota for config, which hashes keys and addresses with keyer, one ratelimit.NewKeyer made, asks stored
// for what the store holds now when config caps it, and reads the clock now. It refuses an allowance for a scope an
// upload doesn't name, one for a scope given before, one with a field below zero or that limits nothing, a config that
// limits nothing at all, a MaxStoredBytes or a MaxStoredBlobs below zero, or one above zero with no stored; and a
// MaxEntries ratelimit refuses.
//
// The quota calls stored while it decides an upload, under its lock, so stored must not call the quota.
func New(config Config, keyer ratelimit.Keyer, stored func() Stored, now func() time.Time) (*Quota, error) {
	var limits []ratelimit.Limit
	for index, allowance := range config.Allowances {
		problem := ""
		switch {
		case !isUploadScope(allowance.Scope):
			problem = "a scope an upload doesn't name"
		case allowance.BytesPerDay < 0 || allowance.BlobsPerDay < 0 || allowance.AtOnce < 0:
			problem = "a field below zero"
		case allowance.BytesPerDay == 0 && allowance.BlobsPerDay == 0 && allowance.AtOnce == 0:
			problem = "nothing limited"
		}
		for _, earlier := range config.Allowances[:index] {
			if earlier.Scope == allowance.Scope && problem == "" {
				problem = "a scope given before"
			}
		}
		if problem != "" {
			return nil, fmt.Errorf("%w: allowance %d (%q): %s", ErrConfig, index, allowance.Scope, problem)
		}
		for _, daily := range []struct {
			class ratelimit.Class
			most  int
		}{{classBytes, allowance.BytesPerDay}, {classBlobs, allowance.BlobsPerDay}} {
			if daily.most > 0 {
				limits = append(limits, ratelimit.Limit{Class: daily.class, Scope: allowance.Scope, Burst: daily.most,
					PerSecond: float64(daily.most) / day.Seconds()})
			}
		}
	}
	switch {
	case config.MaxStoredBytes < 0:
		return nil, fmt.Errorf("%w: a MaxStoredBytes below zero", ErrConfig)
	case config.MaxStoredBlobs < 0:
		return nil, fmt.Errorf("%w: a MaxStoredBlobs below zero", ErrConfig)
	case (config.MaxStoredBytes > 0 || config.MaxStoredBlobs > 0) && stored == nil:
		return nil, fmt.Errorf("%w: a cap with no count of what's stored", ErrConfig)
	case len(config.Allowances) == 0 && config.MaxStoredBytes == 0 && config.MaxStoredBlobs == 0:
		return nil, fmt.Errorf("%w: nothing limited", ErrConfig)
	}
	q := &Quota{
		allowances: append([]Allowance(nil), config.Allowances...),
		maxStored:  config.MaxStoredBytes,
		maxBlobs:   config.MaxStoredBlobs,
		keyer:      keyer,
		stored:     stored,
		now:        now,
		running:    map[ratelimit.Key]int{},
	}
	table, err := ratelimit.NewTable(ratelimit.Config{Limits: limits, MaxEntries: config.MaxEntries},
		func() time.Time { return q.instant })
	if err != nil {
		return nil, fmt.Errorf("%w: %w", ErrConfig, err)
	}
	q.table = table
	return q, nil
}

// Admit takes upload when every allowance and the caps have room for it, and returns its admission, whose Done the
// caller calls when the upload ends. It checks the uploads each scope has going at once, then the day's blobs and
// bytes, then the bytes stored and the blobs stored: what the store holds, what the uploads going now will add, and
// this blob. It
// refuses with a Refusal: for uploads at once, the first allowance's in the config's order that's full; for the
// day's allowances, the one that waits longest, whose wait is when all of them have room. A refusal spends nothing.
// It returns ErrUpload for an upload it can't count.
//
// An admission spends the day's blobs and bytes for good, so an upload that fails still counts against the day.
func (q *Quota) Admit(upload Upload) (*Admission, error) {
	q.lock.Lock()
	defer q.lock.Unlock()
	q.instant = q.now()
	ids, err := q.ids(upload)
	if err != nil {
		return nil, err
	}
	var running []ratelimit.Key
	for index, allowance := range q.allowances {
		if allowance.AtOnce == 0 {
			continue
		}
		key := ids[index].with(classAtOnce)
		if q.running[key] >= allowance.AtOnce {
			return nil, Refusal{Measure: MeasureAtOnce, Scope: allowance.Scope}
		}
		running = append(running, key)
	}
	blobs, bytes := q.dailyKeys(ids)
	if refusal, refused := q.dailyRefusal(blobs, bytes, upload.Bytes); refused {
		return nil, refusal
	}
	if q.maxStored > 0 || q.maxBlobs > 0 {
		stored := q.stored()
		// The room left is worked out from the cap down, so no size a request gives wraps the sum past it.
		if q.maxStored > 0 && int64(upload.Bytes) > q.maxStored-stored.Bytes-q.reserved {
			return nil, Refusal{Measure: MeasureStored}
		}
		if q.maxBlobs > 0 && stored.Blobs+q.going >= q.maxBlobs {
			return nil, Refusal{Measure: MeasureStoredBlobs}
		}
	}
	// Every bucket has been seen to hold its cost at this instant, so these takes pass.
	if len(blobs) > 0 {
		q.table.Take(1, blobs...)
	}
	if len(bytes) > 0 && upload.Bytes > 0 {
		q.table.Take(upload.Bytes, bytes...)
	}
	for _, key := range running {
		q.running[key]++
	}
	q.reserved += int64(upload.Bytes)
	q.going++
	return &Admission{quota: q, running: running, bytes: int64(upload.Bytes)}, nil
}

// Admission is one upload the quota took, which holds its place among the uploads going at once, and its bytes and
// its blob toward the caps, until it's done.
type Admission struct {
	quota   *Quota
	running []ratelimit.Key
	bytes   int64
	done    bool
}

// Done ends the upload: once the store counts the blob it kept, or once the upload has failed. It frees the upload's
// place among those going at once, and its bytes and its blob stop counting toward the caps but as the store counts
// them. Calling it again does nothing.
func (a *Admission) Done() {
	q := a.quota
	q.lock.Lock()
	defer q.lock.Unlock()
	if a.done {
		return
	}
	a.done = true
	for _, key := range a.running {
		if q.running[key]--; q.running[key] <= 0 {
			delete(q.running, key)
		}
	}
	q.reserved -= a.bytes
	q.going--
}

// scopeID is one allowance's ID for an upload, its scope's hash of the key or the network, which each class's
// bucket shares.
type scopeID struct {
	scope ratelimit.Scope
	id    string
}

// with is the bucket's key of class for the ID.
func (s scopeID) with(class ratelimit.Class) ratelimit.Key {
	return ratelimit.Key{Class: class, Scope: s.scope, ID: s.id}
}

// ids is each allowance's ID for upload, in the config's order, hashed by the keyer, or ErrUpload.
func (q *Quota) ids(upload Upload) ([]scopeID, error) {
	if upload.Bytes < 0 {
		return nil, ErrUpload
	}
	home, site := ratelimit.Networks(upload.From)
	ids := make([]scopeID, len(q.allowances))
	for index, allowance := range q.allowances {
		var id string
		switch allowance.Scope {
		case ratelimit.ScopePublicKey:
			id = upload.Key
		case ratelimit.ScopeNetwork64:
			id = home.String()
		case ratelimit.ScopeNetwork48:
			id = site.String()
		case ratelimit.ScopeEveryone:
			ids[index] = scopeID{scope: allowance.Scope}
			continue
		}
		if id == "" || (allowance.Scope != ratelimit.ScopePublicKey && !home.IsValid()) {
			return nil, ErrUpload
		}
		ids[index] = scopeID{scope: allowance.Scope, id: q.keyer.Key("", allowance.Scope, id).ID}
	}
	return ids, nil
}

// dailyKeys is the keys of the buckets of the day's blobs and bytes the IDs spend from, in the config's order.
func (q *Quota) dailyKeys(ids []scopeID) (blobs, bytes []ratelimit.Key) {
	for index, allowance := range q.allowances {
		if allowance.BlobsPerDay > 0 {
			blobs = append(blobs, ids[index].with(classBlobs))
		}
		if allowance.BytesPerDay > 0 {
			bytes = append(bytes, ids[index].with(classBytes))
		}
	}
	return blobs, bytes
}

// dailyRefusal is the refusal of the day's allowances for an upload of size bytes, which spends a blob from each of
// blobs and its bytes from each of bytes, and whether they refuse it: the bucket that waits longest names it. It
// spends nothing: a take of a bucket that lacks its cost at this instant is refused, and gives the wait.
func (q *Quota) dailyRefusal(blobs, bytes []ratelimit.Key, size int) (Refusal, bool) {
	var refusal Refusal
	refused := false
	for _, spend := range []struct {
		measure Measure
		keys    []ratelimit.Key
		cost    int
	}{{MeasureBlobs, blobs, 1}, {MeasureBytes, bytes, size}} {
		if spend.cost == 0 {
			continue
		}
		for _, key := range spend.keys {
			if q.table.Level(key) >= float64(spend.cost) {
				continue
			}
			if wait, _ := q.table.Take(spend.cost, key); !refused || wait > refusal.RetryAfter {
				refusal = Refusal{Measure: spend.measure, Scope: key.Scope, RetryAfter: wait}
				refused = true
			}
		}
	}
	return refusal, refused
}

// isUploadScope reports whether an upload names the ID of scope: its key, its networks, or everyone.
func isUploadScope(scope ratelimit.Scope) bool {
	switch scope {
	case ratelimit.ScopePublicKey, ratelimit.ScopeNetwork64, ratelimit.ScopeNetwork48, ratelimit.ScopeEveryone:
		return true
	}
	return false
}
