// Command area-matcher keeps the watches devices leave beside a relay, the standing searches of an area (package
// watch), and matches each listing the relay takes against them, so a saved search can alert while its app is closed.
//
// Usage:
//
//	area-matcher -config /etc/area-matcher/area-matcher.json -instance /etc/relay/instance.json
//
// The configuration is read once, as the matcher starts, strictly: where the API listens, the origin devices reach it
// at, the profile's file, the folder of its state, its control socket, the kinds of listing it reads (NIP-99's 30402
// when it names none), the relay it reads them from, and its bounds. The instance file (package instance) gives the
// paths of the secrets the profile names. The profile holds what may change while the matcher runs: the push relay
// its alerts go to, with the key and labels its secrets' files hold, the push template set beside the profile and
// the template an alert names, and the limits a watch is read with. The matcher reads the profile again when its file
// changes, or on SIGHUP; a profile that no longer loads leaves the last one that did in force, and says so in the
// log. A configuration that gives what it must, each bound left out keeping its default:
//
//	{"v": 1, "listen": "[::1]:8091", "origin": "https://relay.example.org", "profile": "profile.json",
//	 "state": "/var/lib/area-matcher", "control": "/run/area-matcher/control.sock",
//	 "relay": {"url": "ws://[::1]:7777/", "maxMessage": 131072, "scan": ["/usr/local/bin/relay", "scan"]}}
//
// and a profile, as testdata/profile.json gives it with each limit at its default:
//
//	{"v": 1,
//	 "push": {"url": "https://push.example.org/push/v1", "keyID": 1, "key": "#secret:push-relay-key",
//	          "labels": {"request": "#secret:push-request-label", "answer": "#secret:push-answer-label"},
//	          "templates": "@listings.json", "template": "area.match"}}
//
// A device puts a watch with PUT /watch/v1/<id>, its body the watch (package watch), and deletes it with DELETE there,
// each request with a NIP-98 credential (package httpauth) by the watch's owner, whose key the watch is kept under
// beside its ID (package watchstore), in the state folder; a watch that has ended is dropped within a minute. The
// credential names the configured origin and the path as sent, never the origin a request's header gives, and the
// matcher takes each once: it remembers one for as long as it passes, the age the configuration gives, in memory, so
// a matcher started again within that time could take one more copy of a request it took before it stopped. Its
// answers are those the kit's registrar reads.
//
// It follows the relay's listings (package follow): those the relay holds, read through the relay's own scan of its
// database, which gives every listing of a second however many their authors date into it, then those that arrive
// over the relay's socket; a relay with no scan is read over its socket alone, where the configuration says so. Once
// started again, it carries on from the resume point it keeps in its state folder. It reads each listing through
// package nip99, and finds the watches it matches through the store's index of their cells. It reads the requests to
// delete events (NIP-09) beside the listings, and takes the evictions the relay's moderation sends on its control
// socket (package control), as a takedown or a request to vanish asks; it remembers each removal (package removals),
// so a listing its own author deleted, or an eviction named, never alerts: it's dropped from the alerts waiting, and
// a version of it that comes later is kept out. A listing that ends, as its expiration (NIP-40) says, is dropped
// from them too.
//
// Each watch's alerts are paced by a throttle of its own (package watch): the first listing new to it goes at once, as
// an alert of one, and those that match within its quiet period after it go together at the period's end, as one alert
// with their count. A listing is new to a watch when it was published after its device last saw what its search finds:
// after the watch was put with its search, and after its last alert. A watch put again with the same search, as its
// device renews it, keeps its pace; one put again with another search, or in place of one that has ended, starts
// afresh. The store keeps each watch's pace beside it (watch.Pace), when its search was put and when its last alert
// went, so a watch carries on as it was once the matcher starts again: the follower reads again from its resume point
// less its margin and the longest quiet period of the watches kept, so each listing an alert waited for as the matcher
// stopped is counted again, and that alert goes at the end of the quiet period the last one began, never before; a
// listing an alert counted alerts no more. Each alert is pushed through the push relay the profile names (package
// pushclient), sealed to its key under its labels, as the profile's template, to the pass the watch holds when the
// alert goes: its values are the watch's alert ID (watch.AlertID) and the count, with the alert ID as its collapse ID
// when the template takes one, so a newer alert of the watch replaces the older; the device fetches the listings
// itself. Alerts wait for a few pushers in a bounded queue, which drops and counts one that finds it full; one still
// waiting when the matcher stops is lost.
//
// It logs counts, an hour at a time, and what it recovers from, never a key, a watch's ID, alert ID or values, a pass,
// a credential or a listing, nor the push relay's URL, labels or key.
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

	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/counts"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/httpserver"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/pushclient"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/removals"
	"github.com/noidme-git/NamusKit/relay/replay"
	"github.com/noidme-git/NamusKit/relay/watch"
	"github.com/noidme-git/NamusKit/relay/watchstore"
)

// watchesJournal keeps the watches in the matcher's state folder.
const watchesJournal = "watches"

// expireEvery is how often the matcher drops the watches that have ended.
const expireEvery = time.Minute

// shutdownWait is how long the matcher lets the requests it's answering finish once it's told to stop.
const shutdownWait = 30 * time.Second

// The outcomes the matcher counts beside the API's.
const (
	countHTTPErrors = "http.errors"
	countEnded      = "watches.ended"
)

// countNames are the names of everything the matcher counts, which its hourly line gives.
func countNames() []string {
	return slices.Concat(apiCountNames(), intakeCountNames(), removalCountNames(), alertCountNames(),
		pushCountNames(), []string{countHTTPErrors, countEnded})
}

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	code := run(ctx, os.Args[1:], os.Stderr)
	stop()
	os.Exit(code)
}

// errUsage is arguments the matcher doesn't take: its message says what.
type errUsage string

// Error renders the refusal.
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

// start reads the files args name and runs the matcher until ctx ends: its API, the expiry of its watches, the
// follower of the relay's listings, which hands each on to the intake, the alerts and their pushers, and the control
// socket.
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
	defer closeLogged(store.Close, "the store", log)
	tally, err := counts.New("area-matcher", countNames(), clock, log)
	if err != nil {
		return err
	}
	count := func(name string) { tally.Add(name, 1) }
	relay, err := c.Relay.Open(clock)
	if err != nil {
		return fmt.Errorf("the relay: %w", err)
	}
	points, err := openResume(c.State, log)
	if err != nil {
		return err
	}
	defer closeLogged(points.Close, "the resume journal", log)
	follower, err := newFollower(relay, c.Kinds, points, store, follow.Options{Clock: clock, Log: log})
	if err != nil {
		return err
	}
	queue := newPushQueue(pushQueueAlerts, tally.Add)
	pushes := newPusher(store, profiles.Value, pushclient.Options{Clock: clock, Log: log}, tally.Add)
	alerts := newAlerter(store, func() int { return profiles.Value().limits.MaxCounted }, queue.send, tally.Add)
	api := &watchAPI{store: store, profile: profiles.Value, origin: c.Origin,
		bodyBytes: int64(c.Limits.BodyBytes), credentialAge: time.Duration(c.Limits.CredentialAge),
		spent: replay.New[string](c.Limits.MaxRemembered), events: alerts, now: clock.Now, count: count, log: log}
	memory, err := removals.New(removals.Options{Kinds: c.Kinds})
	if err != nil {
		return err
	}
	removed := newListingRemovals(memory, alerts, tally.Add)
	listings := intake{store: store, alerts: alerts, removals: removed, now: clock.Now, count: tally.Add}
	socket, err := control.Listen(c.Control, control.Mux{Evicter: removed}, control.Options{})
	if err != nil {
		return fmt.Errorf("the control socket: %w", err)
	}
	defer closeLogged(socket.Close, "the control socket", log)
	listener, err := net.Listen("tcp", c.Listen)
	if err != nil {
		return err
	}
	var running sync.WaitGroup
	defer running.Wait()
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	stopped := make(chan error, 2)
	running.Go(func() {
		// The intake takes every listing, so the follower stops only as ctx ends.
		if err := follower.Run(ctx, listings.handle); ctx.Err() == nil {
			stopped <- fmt.Errorf("the follower stopped: %w", err)
			cancel()
		}
	})
	running.Go(func() {
		if err := socket.Serve(ctx); ctx.Err() == nil {
			stopped <- fmt.Errorf("the control socket stopped: %w", err)
			cancel()
		}
	})
	running.Go(func() { tally.Run(ctx) })
	running.Go(func() { alerts.run(ctx, clock) })
	for range pushers {
		running.Go(func() { queue.drain(ctx, pushes) })
	}
	running.Go(func() {
		expire(ctx, store, clock, func(ended []watch.Key) {
			alerts.drop(ended...)
			tally.Add(countEnded, len(ended))
		})
	})
	log("serving")
	if err := httpserver.Serve(ctx, listener, api, httpserver.Options{Limits: c.Limits.Limits,
		BodyBytes: int64(c.Limits.BodyBytes), ShutdownWait: shutdownWait,
		Errors: func() { count(countHTTPErrors) }}); err != nil {
		return fmt.Errorf("the server failed: %w", err)
	}
	select {
	case err := <-stopped:
		return err
	default:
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

// closeLogged closes what, named name, with closeIt, and logs its error.
func closeLogged(closeIt func() error, name string, log func(line string)) {
	if err := closeIt(); err != nil {
		log(name + " didn't close: " + err.Error())
	}
}

// systemClock is the computer's own clock.
type systemClock struct{}

// Now is the computer's time.
func (systemClock) Now() time.Time { return time.Now() }

// After returns a channel that receives the time once d has passed.
func (systemClock) After(d time.Duration) <-chan time.Time { return time.After(d) }
