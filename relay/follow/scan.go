package follow

import (
	"bufio"
	"bytes"
	"context"
	"fmt"
	"io"
	"iter"
	"math"
	"os/exec"
	"path/filepath"
	"slices"

	"github.com/noidme-git/NamusKit/relay/nostr"
)

// ScanOptions say how a scan source runs its command.
type ScanOptions struct {
	// MaxLine is the longest line the source reads, in bytes, which it must give: an event's JSON, so the relay's
	// max_message_length serves. A longer line ends the read with ErrScanOutput.
	MaxLine int
	// Env is the command's environment, each "NAME=value"; nil means an empty one, so the command inherits nothing
	// from the program.
	Env []string
	// Dir is the folder the command runs in; empty means the program's own.
	Dir string
}

// ScanSource is a relay a follower reads stored events from by running a command that prints them, one event's JSON
// on each line, such as a relay's own scan of its database: faster than reads over a socket for a backfill of all
// it holds, as no read is held to the relay's limit. Each read runs the command once, never through a shell: the
// binary, its fixed arguments, then the read's filter as NIP-01's JSON, one argument that always starts with "{", so
// the command never takes it for a flag. Its standard input and error are empty and dropped, its environment is
// ScanOptions' alone, and the context ending kills it and ends the read, even while a process it started, as a
// wrapper script can, still holds its output.
//
// It gives the events the command prints, read as nostr.ParseEvent reads one, in the order it prints them, which must
// be newest first, as Source says, but in a read of IDs no limit can cut short, and stops it once it has given as many
// as the filter's limit, as a relay's scan does when given a limit. A read ends with ErrScanOutput at a line that isn't
// an event, is over ScanOptions' MaxLine, or is an event dated after the one before it where the newest must come
// first, so a command that prints in another order fails a read, rather than the limit cutting off newer events, when
// the fault comes before the limit. It ends with ErrScanFailed when the command fails; its errors never repeat a line.
// It reads no live event: a live read returns ErrScanLive, and New refuses it as the source of a follower that reads
// live, which takes it as Options.Stored, beside a source that reads live. It's a RawSource: RawEvents gives each
// event's JSON as the command printed it. Several goroutines may use it at once.
type ScanSource struct {
	command []string
	opts    ScanOptions
}

// Why a scan source's read ends, besides its context.
const (
	// ErrScanLive is a live read of a scan source, which reads stored events only.
	ErrScanLive Error = "follow: a scan reads stored events only"
	// ErrScanOutput is a line the command printed that isn't an event, is over the line limit, or is an event dated
	// after the one before it in a read whose newest must come first, as Source says. The error that wraps it says
	// which, with nostr's refusal for a line that isn't an event, which names JSON paths, never values.
	ErrScanOutput Error = "follow: the scan printed a line that breaks its rules"
	// ErrScanFailed is a command that didn't start, or exited with a failure. The error that wraps it gives the
	// status, never what the command wrote.
	ErrScanFailed Error = "follow: the scan failed"
)

// NewScanSource makes a source that runs command, the binary's absolute path and the arguments it takes before the
// filter. It returns ErrOptions with no command, a binary on a path that isn't absolute, which would be looked for
// on the program's PATH, or options without a line limit.
func NewScanSource(command []string, opts ScanOptions) (*ScanSource, error) {
	if len(command) == 0 || !filepath.IsAbs(command[0]) || opts.MaxLine <= 0 {
		return nil, ErrOptions
	}
	opts.Env = append([]string{}, opts.Env...)
	return &ScanSource{command: slices.Clone(command), opts: opts}, nil
}

// Events reads the stored events f matches, as Source says, by running the command once, as the sequence is ranged.
func (s *ScanSource) Events(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[nostr.Event, error], error) {
	return eventsOf(s.RawEvents(ctx, f, live))
}

// RawEvents reads the stored events f matches as Events does, and gives each with its JSON as the command printed
// it, the line without its end.
func (s *ScanSource) RawEvents(ctx context.Context, f nostr.Filter, live bool) (iter.Seq2[Raw, error], error) {
	if live {
		return nil, ErrScanLive
	}
	filter, err := f.MarshalJSON()
	if err != nil {
		return nil, err
	}
	return func(yield func(Raw, error) bool) {
		running, kill := context.WithCancel(ctx)
		defer kill()
		scan := exec.CommandContext(running, s.command[0], append(slices.Clone(s.command[1:]), string(filter))...)
		scan.Env, scan.Dir = s.opts.Env, s.opts.Dir
		out, err := scan.StdoutPipe()
		if err == nil {
			err = scan.Start()
		}
		if err != nil {
			yield(Raw{}, fmt.Errorf("%w: %w", ErrScanFailed, err))
			return
		}
		// Killing the command doesn't end its output while a process it started holds it, so the read closes it.
		unwatch := context.AfterFunc(running, func() { _ = out.Close() })
		defer unwatch()
		ended := s.give(out, f.Limit, newestFirst(f), yield)
		if ended != nil {
			// The read stopped before the command's output ended: at its limit, at a line it refused, or for its
			// caller. The command has nothing more to give it.
			kill()
		}
		failed := scan.Wait()
		switch {
		case ended == errStopped:
		case ctx.Err() != nil:
			yield(Raw{}, ctx.Err())
		case ended == errLimit:
		case ended != nil:
			yield(Raw{}, ended)
		case failed != nil:
			yield(Raw{}, fmt.Errorf("%w: %w", ErrScanFailed, failed))
		}
	}, nil
}

// How a read ends before its command does, besides a line it refuses.
const (
	// errLimit is a read that gave as many events as its limit.
	errLimit Error = "follow: the scan gave its limit"
	// errStopped is a read whose caller stopped ranging it, which takes no error.
	errStopped Error = "follow: the scan's range stopped"
	// errOrder is an event dated after the one printed before it, which ErrScanOutput wraps.
	errOrder Error = "an event dated after the one before it, where the newest come first"
)

// newestFirst reports whether a read of f must give its events newest first, so that a limit that cuts it short keeps
// the newest: every read but one of IDs no limit can cut short, as it has none or one of at least as many, which a
// relay may look up by ID and give in another order.
func newestFirst(f nostr.Filter) bool {
	return f.IDs == nil || f.Limit != nil && int64(len(f.IDs)) > *f.Limit
}

// give reads the events the command prints and gives them to yield, each with a copy of its line, as the scanner
// fills its buffer again, up to limit, each dated no later than the one before it when ordered, and returns how the
// read ended before the command's output did, or nil once it read all of it.
func (s *ScanSource) give(out io.Reader, limit *int64, ordered bool, yield func(Raw, error) bool) error {
	// A scanner takes a line shorter than its largest buffer, so the buffer may grow to one byte past the limit.
	largest := s.opts.MaxLine
	if largest < math.MaxInt {
		largest++
	}
	lines := bufio.NewScanner(out)
	lines.Buffer(make([]byte, 0, min(largest, 64<<10)), largest)
	var before int64 // the created_at of the event before, once one was given
	for given := int64(0); ; given++ {
		if limit != nil && given >= *limit {
			return errLimit
		}
		if !lines.Scan() {
			break
		}
		e, err := nostr.ParseEvent(lines.Bytes())
		if err != nil {
			return fmt.Errorf("%w: %w", ErrScanOutput, err)
		}
		if ordered && given > 0 && e.CreatedAt > before {
			return fmt.Errorf("%w: %w", ErrScanOutput, errOrder)
		}
		before = e.CreatedAt
		if !yield(Raw{Event: e, JSON: bytes.Clone(lines.Bytes())}, nil) {
			return errStopped
		}
	}
	if err := lines.Err(); err != nil {
		return fmt.Errorf("%w: %w", ErrScanOutput, err)
	}
	return nil
}
