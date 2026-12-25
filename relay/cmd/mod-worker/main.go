// Command mod-worker is a relay operator's moderation worker: it takes the reports people send the operator and the
// drafts the relay's own services write, opens a moderation case for each, answers the reporter, and carries out what
// each case asks next. It reads one configuration file:
//
//	mod-worker -config <file>
//
// The configuration names the instance file, whose moderation module gives the folder the worker keeps its stores
// in, its moderation profile and how long its cases' material and evidence are kept; the relay it follows and
// publishes to, on loopback, and the scan its stored events are read through; the command that changes the relay's
// store; the spool of drafts; the ban list; and, when given, where the data-rights export route listens. The profile
// names the worker's keys, each by the secret whose file holds it: the operator's key, which signs and wraps its
// notices; the report key, a key of its own that people's devices wrap reports to; the audit key, which signs the case
// journal's checkpoints; and the sealed store's master key and the public half of its evidence key. A key file others
// than its owner may read is refused.
//
// It follows the gift wraps made for the report key, the stored ones through the relay's scan, and takes each into
// its case with package intake: it answers the reporter at once from the operator's key, moves the case to
// acknowledged, runs the case's automatic hold with the executor, and last deletes the wrap from the relay's store. It
// takes the spool's drafts the same way, a pass every ten seconds. As it starts and then each hour, it shreds the case
// material whose retention, and any legal hold on it, has ended, records each case whose material is all gone as
// shredded, and signs the case journal's last lines. It serves the export route on loopback, behind the operator's
// proxy, which alone reaches it from outside.
//
// It writes counts to standard error, an hour's at a time, and a line for each loop that fails, never an event, a
// report, a key or an address. It runs until it's interrupted or terminated, then exits 0; it exits 1 when it can't
// start, and 2 for a command line it doesn't take.
//
// Level: organism.
package main

import (
	"context"
	"crypto/rand"
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/signal"
	"sync"
	"syscall"
	"time"

	"github.com/noidme-git/NamusKit/relay/counts"
	"github.com/noidme-git/NamusKit/relay/executor"
)

// main runs the command until it's interrupted or terminated.
func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	code := run(ctx, os.Args[1:], os.Stdin, os.Stdout, os.Stderr)
	stop()
	os.Exit(code)
}

// run runs the command with args until ctx ends, writing its lines to stderr, one at a time, and returns its exit
// code: 0 once ctx ends, 1 for a worker that can't start, and 2 for a command line it doesn't take. With -control, it
// bridges a staff session between stdin and stdout and the worker's staff channel instead, until the session ends.
func run(ctx context.Context, args []string, stdin io.Reader, stdout, stderr io.Writer) int {
	var lock sync.Mutex
	log := func(line string) {
		lock.Lock()
		defer lock.Unlock()
		_, _ = fmt.Fprintln(stderr, line)
	}
	set := flag.NewFlagSet("mod-worker", flag.ContinueOnError)
	set.SetOutput(io.Discard)
	path := set.String("config", "", "the worker's configuration file")
	carry := set.Bool("control", false, "bridge a staff session to the worker's staff channel")
	member := set.String("staff", "", "the member of staff the session is for, by their identity")
	if err := set.Parse(args); err != nil || *path == "" || set.NArg() > 0 || *carry != (*member != "") ||
		*carry && !isMember(*member) {
		log("usage: mod-worker -config <file> [-control -staff <member>]")
		return 2
	}
	if *carry {
		if err := bridgeTo(ctx, *path, *member, stdin, stdout); err != nil {
			log("mod-worker: " + err.Error())
			return 1
		}
		return 0
	}
	if err := serve(ctx, *path, systemClock{}, log); err != nil {
		log("mod-worker: " + err.Error())
		return 1
	}
	return 0
}

// publishWait is how long the worker waits for the relay to answer an event it publishes.
const publishWait = 30 * time.Second

// serve opens the worker the configuration at path sets up, on clock, and runs it until ctx ends, serving the export
// route beside it when the configuration gives one. It returns an error when the worker can't start.
func serve(ctx context.Context, path string, clock systemClock, log func(line string)) error {
	s, err := readSetting(path)
	if err != nil {
		return err
	}
	keys, err := loadKeys(s.scope, s.profile.Keys, rand.Reader)
	if err != nil {
		return err
	}
	link, err := s.config.Relay.link(clock)
	if err != nil {
		return err
	}
	store, err := executor.NewStrfry(s.config.Store, executor.StrfryOptions{})
	if err != nil {
		return err
	}
	alerts, err := notifierFor(s)
	if err != nil {
		return err
	}
	tally, err := counts.New("mod-worker", countNames(), clock, log)
	if err != nil {
		return err
	}
	go tally.Run(ctx)
	o, err := openWorker(s, keys, parts{link: link, publisher: socketPublisher{url: s.config.Relay.URL,
		dial: s.config.Relay.dialOptions(clock), clock: clock, wait: publishWait}, store: store, notifier: alerts,
		clock: clock, random: rand.Reader, tally: tally, log: log})
	if err != nil {
		return err
	}
	defer o.close()
	if c := s.config.Export; c != nil {
		handler, err := newExportHandler(o.rights, *c, clock.Now, rand.Reader, tally)
		if err != nil {
			return err
		}
		stop, err := listen(exportServer(handler, *c, tally), log)
		if err != nil {
			return err
		}
		defer stop()
	}
	return ignoreEnd(o.run(ctx, log))
}

// shutdownWait is how long the export route's server waits for the requests it's answering when the worker stops.
const shutdownWait = 10 * time.Second

// listen serves server at its address, on its own goroutine, and returns what stops it, which waits shutdownWait for
// the requests it's answering. It logs a line when the server stops serving before it's stopped.
func listen(server *http.Server, log func(line string)) (stop func(), err error) {
	listener, err := net.Listen("tcp", server.Addr)
	if err != nil {
		return nil, err
	}
	go func() {
		if err := server.Serve(listener); !errors.Is(err, http.ErrServerClosed) {
			log("mod-worker: the export route stopped serving")
		}
	}()
	return func() {
		ctx, cancel := context.WithTimeout(context.Background(), shutdownWait)
		defer cancel()
		_ = server.Shutdown(ctx)
	}, nil
}

// ignoreEnd is err, but nil for a context's end, which is how the worker is stopped.
func ignoreEnd(err error) error {
	if errors.Is(err, context.Canceled) || errors.Is(err, context.DeadlineExceeded) {
		return nil
	}
	return err
}

// systemClock is the computer's own clock.
type systemClock struct{}

// Now is the time.
func (systemClock) Now() time.Time { return time.Now() }

// After returns a channel that receives the time once d has passed.
func (systemClock) After(d time.Duration) <-chan time.Time { return time.After(d) }
