package blobstore

import (
	"context"
	"errors"
	"fmt"
	"net/url"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/purge"
)

// Error is a refusal of the package's.
type Error string

// Error renders the refusal.
func (e Error) Error() string {
	return string(e)
}

// ErrOptions is a Sweeper's options that break their rules.
const ErrOptions Error = "blobstore: options a sweeper can't sweep with"

// DefaultEvery is how often a Sweeper sweeps when its options don't say: an hour, well within the shortest retention
// clock a namespace gives, two days for an orphan.
const DefaultEvery = time.Hour

// SweeperOptions are what a Sweeper is made with: the namespace's blobs and rules, the relay whose events name them,
// and the cache in front of the server.
type SweeperOptions struct {
	// Index keeps the namespace's blobs, and deletes them. It is required.
	Index *Index
	// Lifecycle decides, by the namespace's policy, which blobs are kept, on the clock Clock gives. It is required.
	Lifecycle *bloblife.Lifecycle
	// Purger drops the copies a cache keeps of the URLs of a blob that's deleted or quarantined; nil means
	// purge.NoCache, for a server no cache stands in front of.
	Purger contract.CachePurger
	// Origins are the namespace's origins, each a URL's scheme and host, such as "https://blobs.example": an event
	// names a blob by its URL at one of them, and a purge drops its URLs at each (bloblife.Record's URLs). Required
	// with a Source, a Stored or a Purger.
	Origins []string
	// Source is the relay whose stored events name the namespace's blobs, as a follower reads it (package follow): a
	// SocketSource on the relay's own port. Each sweep reads the stored events whole, as a follower that backfills
	// only, from Stored, or from Source where Stored is nil. Nil, with no Stored, for a namespace whose blobs no event
	// names, such as sealed bytes in transit: then a sweep finds no blob named, so a policy with an OrphanAfter
	// deletes each blob that long after its upload.
	Source follow.Source
	// Stored is where each sweep reads the relay's stored events, as follow.Options.Stored: the relay's own scan of
	// its database, a ScanSource, which is the default for a relay that has one, beside Source or alone. A scan reads
	// a second whole, however many events an author dates into it; a read over the socket gives a second's events
	// only as far as the relay's cap on a read, so a blob that only an event past the cap names would be deleted while
	// in use. Nil means Source, for a relay with no scan, or a test.
	Stored follow.Source
	// Filter matches the events that may name the namespace's blobs, such as the kinds an app puts photos in; the
	// zero Filter reads every event the relay stores. It takes no since or until: a sweep reads every stored event it
	// matches, whatever its date, as only that tells which blobs no event names. Nor does it take a limit or a search,
	// which a follower refuses.
	Filter nostr.Filter
	// Every is how often Run sweeps, and the longest a sweep reads the relay before it gives up; zero means
	// DefaultEvery.
	Every time.Duration
	// Clock is the time a sweeper waits by, and its follower dates and waits by: the clock whose Now made Lifecycle.
	// Nil means the system's.
	Clock follow.Clock
	// Log takes a line for each sweep, with its counts, and each failure, and the follower's lines; nil means none. A
	// line never holds a blob's hash, an event or a URL.
	Log func(line string)
}

// Sweeper deletes the blobs a namespace's retention rules no longer keep (bloblife's Retain), on the clock, and purges
// what the server owes the cache in front of it. Each sweep reads the relay's stored events through a follower that
// backfills only, made anew so it reads them all, from the relay's scan by default (SweeperOptions' Stored), and finds
// the blobs they name, by their URLs; it marks each of those the index holds named now (bloblife's Reference), then
// asks Retain of every blob, and deletes those it doesn't keep, their bytes and then their records, as one pass of the
// index. Only a whole read tells which blobs no event names: a sweep that can't read the relay whole within its period
// keeps every blob, and says so. Last, it purges each blob a purge is owed for, its own deletions' and the server's,
// and tries those that fail again at the next sweep.
//
// The blobs a read finds are bounded by the blobs the index holds, however many URLs the events give. Several
// goroutines may use a sweeper at once: each pass of the index waits for the one before it, and a purge two of them
// make at once drops the same copies twice, which is no harm.
type Sweeper struct {
	index     *Index
	lifecycle *bloblife.Lifecycle
	purger    contract.CachePurger
	origins   []string
	source    follow.Source // the follower's source: Source, or Stored where there's no Source
	stored    follow.Source
	filter    nostr.Filter
	every     time.Duration
	clock     follow.Clock
	log       func(line string)
}

// NewSweeper makes a Sweeper, or refuses options that break their rules: with an error that wraps ErrOptions and says
// which, for no Index or Lifecycle, a Source, a Stored or a Purger with no Origins, an origin that isn't a URL's
// scheme and host alone, a Filter with a since or an until, or an Every below zero; and with follow.New's error for a
// Filter no follower reads.
func NewSweeper(options SweeperOptions) (*Sweeper, error) {
	switch {
	case options.Index == nil || options.Lifecycle == nil:
		return nil, fmt.Errorf("%w: no Index or no Lifecycle", ErrOptions)
	case (options.Source != nil || options.Stored != nil) && len(options.Origins) == 0:
		return nil, fmt.Errorf("%w: a relay to read and no Origins to find its blobs' URLs at", ErrOptions)
	case options.Purger != nil && len(options.Origins) == 0:
		return nil, fmt.Errorf("%w: a Purger and no Origins to purge its blobs' URLs at", ErrOptions)
	case options.Filter.Since != nil || options.Filter.Until != nil:
		return nil, fmt.Errorf("%w: a Filter with a since or an until, as a sweep reads every stored event", ErrOptions)
	case options.Every < 0:
		return nil, fmt.Errorf("%w: an Every below zero", ErrOptions)
	}
	s := &Sweeper{index: options.Index, lifecycle: options.Lifecycle, purger: options.Purger,
		source: options.Source, stored: options.Stored, filter: options.Filter, every: options.Every,
		clock: options.Clock, log: options.Log}
	if s.source == nil {
		// A follower that backfills only reads its source for nothing beside Stored, so a scan alone serves as both.
		s.source = s.stored
	}
	for _, origin := range options.Origins {
		if !isOrigin(origin) {
			return nil, fmt.Errorf("%w: an origin that isn't a URL's scheme and host alone", ErrOptions)
		}
		s.origins = append(s.origins, strings.TrimSuffix(origin, "/"))
	}
	if s.purger == nil {
		s.purger = purge.NoCache{}
	}
	if s.every == 0 {
		s.every = DefaultEvery
	}
	if s.clock == nil {
		s.clock = systemClock{}
	}
	if s.source != nil {
		if _, err := s.follower(); err != nil {
			return nil, err
		}
	}
	return s, nil
}

// isOrigin reports whether text is an origin: an http or https URL's scheme and host, with a port or none, and no
// path but a slash, query, fragment or user.
func isOrigin(text string) bool {
	parsed, err := url.Parse(text)
	return err == nil && (parsed.Scheme == "https" || parsed.Scheme == "http") && parsed.Host != "" &&
		(parsed.Path == "" || parsed.Path == "/") && parsed.User == nil && !parsed.ForceQuery &&
		parsed.RawQuery == "" && parsed.Fragment == "" && parsed.Opaque == ""
}

// follower makes the follower a sweep reads the relay through: one that backfills only, with no resume point, so it
// reads every stored event the filter matches, from Stored, or from the source where Stored is nil. It remembers no
// more IDs than a page holds, the fewest a follower takes: an event read twice names the same blobs again, which is
// no harm.
func (s *Sweeper) follower() (*follow.Follower, error) {
	return follow.New(s.source, s.filter, follow.Options{Mode: follow.BackfillOnly, Stored: s.stored,
		Window: follow.DefaultPage, Clock: s.clock, Log: s.log})
}

// Run sweeps as it starts, and then each time Every passes on the clock, until ctx ends, when it returns ctx's error.
// A sweep that fails has logged what failed, and the next tries again.
func (s *Sweeper) Run(ctx context.Context) error {
	for {
		_ = s.Sweep(ctx)
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-s.clock.After(s.every):
		}
	}
}

// Sweep sweeps once, as Sweeper says: it reads the relay, marks the blobs it found named, deletes those retention no
// longer keeps, and purges what's owed. It returns the errors of each step, joined: a read of the relay that ended
// first, which deletes nothing; the index's, as a blob the store couldn't remove; and the purges'. It logs a line of
// counts, and the read's error, which names what failed and never an event; the others' only by their counts, as a
// store's or a cache's error may name a blob.
func (s *Sweeper) Sweep(ctx context.Context) error {
	named, read := s.named(ctx)
	removals := map[bloblife.Removal]int{}
	var kept error
	if read == nil {
		kept = s.index.UpdateEach(func(record bloblife.Record) (bloblife.Record, bloblife.Effects, error) {
			if named[record.Blob.Hash] {
				record = s.lifecycle.Reference(record)
			}
			effects := s.lifecycle.Retain(record)
			if effects.Removal != "" {
				removals[effects.Removal]++
			}
			return record, effects, nil
		})
	} else {
		s.logf("blobstore: the relay wasn't read whole within a sweep's time, so no blob was deleted: %v", read)
		read = fmt.Errorf("blobstore: the relay wasn't read whole, so no blob was deleted: %w", read)
	}
	purged, unpurged := s.purge(ctx)
	s.logf("blobstore: swept: %d blobs named; %d orphaned, %d unused, %d expired and %d unowned to delete; %d "+
		"failures keeping what was decided; %d purged, %d purges failed", len(named), removals[bloblife.Orphaned],
		removals[bloblife.Unused], removals[bloblife.Expired], removals[bloblife.Unowned], count(kept), purged,
		count(unpurged))
	return errors.Join(read, kept, unpurged)
}

// count is how many errors err holds: none for nil, each one errors.Join joined, or one.
func count(err error) int {
	if joined, isJoined := err.(interface{ Unwrap() []error }); isJoined {
		return len(joined.Unwrap())
	}
	if err != nil {
		return 1
	}
	return 0
}

// named reads the relay's stored events whole, within the sweep's period, and returns the hashes of the blobs the
// index holds that they name. It returns the error that ended the read first, with what it found, which tells
// nothing of the blobs no event names; a sweeper with no source names none.
func (s *Sweeper) named(ctx context.Context) (map[string]bool, error) {
	named := map[string]bool{}
	if s.source == nil {
		return named, nil
	}
	held := map[string]bool{}
	for record := range s.index.Records() {
		held[record.Blob.Hash] = true
	}
	follower, err := s.follower()
	if err != nil {
		return named, err
	}
	read, end := context.WithCancel(ctx)
	defer end()
	go func() {
		select {
		case <-s.clock.After(s.every):
			end()
		case <-read.Done():
		}
	}()
	err = follower.Run(read, func(event nostr.Event) error {
		hashesNamed(event, s.origins, func(hash string) {
			if held[hash] {
				named[hash] = true
			}
		})
		return nil
	})
	return named, err
}

// Purge purges each blob a purge is owed for, as the index lists them: it drops the copies a cache keeps of the
// blob's URLs at each origin, and then tells the index the purge is done. A purge that fails stays owed, for the next
// sweep, and Purge returns its error, joined with the others'. The server calls it once it has kept a decision whose
// Effects ask for a purge, so a cache drops a blob at once, not at the next sweep.
func (s *Sweeper) Purge(ctx context.Context) error {
	_, err := s.purge(ctx)
	return err
}

// purge purges as Purge does, and counts the purges done. A sweeper with no origins has no cache in front of it
// (purge.NoCache), as NewSweeper refuses a Purger with none.
func (s *Sweeper) purge(ctx context.Context) (int, error) {
	var errs []error
	done := 0
	for _, blob := range s.index.Purges() {
		if err := s.purger.Purge(ctx, (bloblife.Record{Blob: blob}).URLs(s.origins...)); err != nil {
			errs = append(errs, err)
			continue
		}
		if err := s.index.Purged(blob.Hash); err != nil {
			errs = append(errs, err)
			continue
		}
		done++
	}
	return done, errors.Join(errs...)
}

// logf writes a line to the sweeper's log, when it has one.
func (s *Sweeper) logf(format string, values ...any) {
	if s.log != nil {
		s.log(fmt.Sprintf(format, values...))
	}
}

// systemClock is the computer's own clock.
type systemClock struct{}

// Now is the computer's time.
func (systemClock) Now() time.Time { return time.Now() }

// After returns a channel that receives the time once d has passed.
func (systemClock) After(d time.Duration) <-chan time.Time { return time.After(d) }
