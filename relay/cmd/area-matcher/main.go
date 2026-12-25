// Command area-matcher keeps the watches devices leave beside a relay, the standing searches of an area (package
// watch), and matches each listing the relay takes against them, so a saved search can alert while its app is closed.
//
// Usage:
//
//	area-matcher -config /etc/area-matcher/area-matcher.json -instance /etc/relay/instance.json
//
// The configuration is read once, as the matcher starts, strictly: where the API listens, the origin devices reach it
// at, the profile's file, the folder of its state, the kinds of listing it reads (NIP-99's 30402 when it names none),
// the relay it reads them from, and its bounds. The instance file (package instance) gives the paths of the secrets the
// profile names. The profile holds what may change while the matcher runs: the push relay its alerts go to, with the
// key and labels its secrets' files hold, the push template set beside the profile and the template an alert names,
// and the limits a watch is read with. The matcher reads the profile again when its file changes, or on SIGHUP; a
// profile that no longer loads leaves the last one that did in force, and says so in the log.
//
// It exits 0 once it has stopped, on SIGINT or SIGTERM, 1 for a file it refuses or a part that fails, and 2 for
// arguments it doesn't take.
//
// Level: organism.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"os"
	"os/signal"
	"path/filepath"
	"slices"
	"sync"
	"syscall"
	"time"

	"github.com/noidme-git/NamusKit/relay/counts"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/watch"
	"github.com/noidme-git/NamusKit/relay/watchstore"
)

// The journals the matcher keeps in its state folder.
const (
	// watchesJournal keeps the watches.
	watchesJournal = "watches"
)

// expireEvery is how often the matcher drops the watches that have ended.
const expireEvery = time.Minute

// The outcomes the matcher counts beside the API's.
const (
	countHTTPErrors = "http.errors"
	countEnded      = "watches.ended"
)

// countNames are the names of everything the matcher counts, which its hourly line gives.
func countNames() []string {
	return slices.Concat(apiCountNames(), []string{countHTTPErrors, countEnded})
}

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	code := run(ctx, os.Args[1:], os.Stderr)
	stop()
	os.Exit(code)
}

// errUsage is arguments the matcher doesn't take: its message says what.
type errUsage string

func (e errUsage) Error() string { return string(e) }

// usage says how the matcher is run.
const usage = "usage: area-matcher -config <file> -instance <file>"

// run runs the matcher args name until ctx ends, logging to stderr, and returns its exit code: 0 once it has stopped,
// 1 for a file it refuses or a part that fails, and 2 for arguments it doesn't take.
func run(ctx context.Context, args []string, stderr io.Writer) int {
	var lock sync.Mutex
	log := func(line string) {
		lock.Lock()
		defer lock.Unlock()
		_, _ = fmt.Fprintln(stderr, "area-matcher: "+line)
	}
	err := start(ctx, args, log)
	if wrongUse, isUsage := errors.AsType[errUsage](err); isUsage {
		_, _ = fmt.Fprintf(stderr, "area-matcher: %v\n%s\n", wrongUse, usage)
		return 2
	}
	if err != nil {
		log(err.Error())
		return 1
	}
	return 0
}

// start reads the files args name and runs the matcher until ctx ends: its API, and the expiry of its watches.
func start(ctx context.Context, args []string, log func(line string)) error {
	configPath, instancePath, err := readFlags(args)
	if err != nil {
		return err
	}
	c, err := readConfig(configPath)
	if err != nil {
		return fmt.Errorf("the configuration is refused: %w", err)
	}
	read, err := readInstance(instancePath)
	if err != nil {
		return err
	}
	clock := systemClock{}
	hangups := make(chan os.Signal, 1)
	signal.Notify(hangups, syscall.SIGHUP)
	defer signal.Stop(hangups)
	profiles, err := reload.Open(c.Profile, loadProfile(read.Scope(filepath.ToSlash(c.Profile), nil)),
		reload.Options{Now: clock.Now, Signals: hangups, Log: log})
	if err != nil {
		return fmt.Errorf("the profile is refused: %w", err)
	}
	store, err := watchstore.Open(watchstore.Options{Dir: c.State, Name: watchesJournal,
		Limits: watchstore.Limits{MaxPerOwner: c.Store.MaxPerOwner, MaxWatches: c.Store.MaxWatches}, Now: clock.Now,
		Log: log})
	if err != nil {
		return err
	}
	defer store.Close()
	tally, err := counts.New("area-matcher", countNames(), clock, log)
	if err != nil {
		return err
	}
	count := func(name string) { tally.Add(name, 1) }
	api := newWatchAPI(watchAPIParts{store: store, profile: profiles.Value, origin: c.Origin,
		bodyBytes: int64(c.Limits.BodyBytes), spent: newSpentCredentials(c.Limits.MaxRemembered), now: clock.Now,
		count: count, log: log})
	listener, err := net.Listen("tcp", c.Listen)
	if err != nil {
		return err
	}
	var running sync.WaitGroup
	defer running.Wait()
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	running.Go(func() { tally.Run(ctx) })
	running.Go(func() {
		expire(ctx, store, clock, func(ended []watch.Key) { tally.Add(countEnded, len(ended)) })
	})
	log("serving")
	if err := serve(ctx, listener, api, c.Limits, func() { count(countHTTPErrors) }); err != nil {
		return fmt.Errorf("the server failed: %w", err)
	}
	log("stopped")
	return nil
}

// readFlags reads the files args name: the configuration's and the instance's, both needed.
func readFlags(args []string) (configPath, instancePath string, err error) {
	flags := flag.NewFlagSet("area-matcher", flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	flags.StringVar(&configPath, "config", "", "the configuration file")
	flags.StringVar(&instancePath, "instance", "", "the instance file, which gives the secrets' paths")
	if err := flags.Parse(args); err != nil {
		return "", "", errUsage(err.Error())
	}
	switch {
	case flags.NArg() > 0:
		return "", "", errUsage("an argument that isn't a flag")
	case configPath == "":
		return "", "", errUsage("-config is required")
	case instancePath == "":
		return "", "", errUsage("-instance is required")
	}
	return configPath, instancePath, nil
}

// readInstance reads the instance file at path.
func readInstance(path string) (instance.Instance, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return instance.Instance{}, err
	}
	read, err := instance.Parse(data)
	if err != nil {
		return instance.Instance{}, fmt.Errorf("the instance is refused: %w", err)
	}
	return read, nil
}

// expire drops the watches that have ended from store, each expireEvery on clock, and tells ended which, until ctx
// ends.
func expire(ctx context.Context, store *watchstore.Store, clock follow.Clock, ended func(keys []watch.Key)) {
	for {
		select {
		case <-ctx.Done():
			return
		case <-clock.After(expireEvery):
			ended(store.Expire())
		}
	}
}

// systemClock is the computer's own clock.
type systemClock struct{}

// Now is the computer's time.
func (systemClock) Now() time.Time { return time.Now() }

// After returns a channel that receives the time once d has passed.
func (systemClock) After(d time.Duration) <-chan time.Time { return time.After(d) }
