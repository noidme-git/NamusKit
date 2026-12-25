// Command blob-server serves blobs over HTTP, on the routes Blossom's BUDs give, for several apps at once: each
// request's host picks its namespace, with that namespace's own profile, store and quotas.
//
//   - GET and HEAD /<sha256>[.ext] serve a blob the namespace serves, with ranges, its stored type as its
//     Content-Type, and X-Content-Type-Options: nosniff. At one of its own URLs a cache may keep it a year, which a
//     purge drops once a purger is configured (see below); anywhere else, nothing.
//   - PUT /upload takes a blob from a key its authorization proves, within the quota, hashed as it arrives, and then
//     checked against the namespace's rules, a few uploads at once across the server, so a client on a slow network
//     holds no check; HEAD /upload answers the same checks from what the request declares, before any byte is sent
//     (BUD-06).
//   - DELETE /<sha256> removes its owner from a blob; GET /list/<pubkey> lists a key's own blobs; and, where the
//     namespace takes reports, PUT /report hands a report of blobs to the moderators (BUD-09), as many as each home's
//     and each site's network may send by the namespace's report pace, counted before a report is read.
//   - In a namespace with a classifier, each new blob is checked, and served only once it's found clean.
//   - In a namespace with a relay, the sweeps delete the blobs its events no longer name, and relayKnown uploaders
//     are the authors of its events. The server reads the events the relay holds through the relay's own scan of its
//     database, which gives every event of a second, however many an author dates into it, and those that arrive over
//     the relay's socket; a relay with no scan is read over its socket alone, where the configuration says so.
//
// The command configures no cache purger yet: each namespace purges with purge.NoCache, the purger of a server no
// cache stands in front of. So no shared cache, such as a CDN, may stand in front of the server until a purger for it
// is configured: a blob taken down or quarantined would stay served from the cache's copy for up to a year, as the
// year-long Cache-Control at its own URLs lets it.
//
// Every refusal carries X-Reason, a reason as package nostr writes one, in fixed words that never repeat what the
// request held: a refusal by a namespace's rules or its policy gives its id as the rule, after the words its profile
// gives for that id, or else the server's own. The server logs counts, an hour at a time, and never a key, an
// address, a hash or a URL.
//
// The kit gives profiles to start a namespace from, in relay/templates/blob:
//
//   - public-images.json, for photos anyone may see: JPEG of up to 2 MiB and 4096 pixels a side, and 4 megapixels in
//     all, which bounds the memory each check takes; with no metadata; from the keys its relay knows, those with an
//     accepted event there, however long ago, while the bound on the keys known keeps them; served only once a
//     classifier finds each clean, so the server opens it only with a classifier to check them; open to reports; and
//     deleted when no event named it within two days of its upload, or none has for 30 days. Add image/png to its
//     types to take PNG too.
//   - sealed-transit.json, for files sealed on the phone for the people they're sent to: application/octet-stream in
//     chunks of up to 4 MiB, taken unread and served at once, and deleted two days after their upload. Any key may
//     upload, as each such key is made for one file, so its allowances are each network's.
//
// Usage:
//
//	blob-server -config /etc/relay/blob-server.json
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
	"path/filepath"
	"sync"
	"syscall"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/blobstore"
	"github.com/noidme-git/NamusKit/relay/counts"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/spool"
)

// shutdownWait is how long the server lets the requests it's answering finish once it's told to stop.
const shutdownWait = 30 * time.Second

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	code := run(ctx, os.Args[1:], os.Stderr)
	stop()
	os.Exit(code)
}

// run serves the configuration args name until ctx ends, logging to stderr, and returns the exit code: 0 once it
// has stopped, 1 for a configuration it refuses or a server that fails, and 2 for arguments it doesn't take.
func run(ctx context.Context, args []string, stderr io.Writer) int {
	var lock sync.Mutex
	log := func(line string) {
		lock.Lock()
		defer lock.Unlock()
		_, _ = fmt.Fprintln(stderr, "blob-server: "+line)
	}
	flags := flag.NewFlagSet("blob-server", flag.ContinueOnError)
	flags.SetOutput(stderr)
	path := flags.String("config", "", "the server's configuration `file`")
	if err := flags.Parse(args); err != nil {
		return 2
	}
	if *path == "" || flags.NArg() > 0 {
		flags.Usage()
		return 2
	}
	c, err := readConfig(*path)
	if err != nil {
		log("the configuration is refused: " + err.Error())
		return 1
	}
	sites, closeAll, err := openSites(c, systemClock{}, log)
	if err != nil {
		log(err.Error())
		return 1
	}
	defer closeAll()
	if err := serve(ctx, c, sites, log); err != nil {
		log("the server failed: " + err.Error())
		return 1
	}
	return 0
}

// openSites opens each namespace the configuration gives, on clock, sharing one set of checks of uploads against
// their rules, and returns them, and what closes their files; it closes what it opened when one fails.
func openSites(c serverConfig, clock follow.Clock, log func(line string)) ([]blob.Namespace[*site], func(), error) {
	var closers []func() error
	closeAll := func() {
		for _, closeOne := range closers {
			_ = closeOne()
		}
	}
	ruleChecks := newRuleChecks()
	var list []blob.Namespace[*site]
	for _, space := range c.namespaces() {
		s, closer, err := openSite(space.Profile, clock, ruleChecks, log)
		closers = append(closers, closer...)
		if err != nil {
			closeAll()
			return nil, nil, fmt.Errorf("namespace %s: %w", space.Name, err)
		}
		list = append(list, blob.Namespace[*site]{Name: space.Name, Hosts: space.Hosts, Store: space.Store,
			Profile: s})
	}
	return list, closeAll, nil
}

// openSite opens one namespace: its profile, its store and index under its store root, its spool, its ban list and
// its relay; and returns its site, which checks uploads against its rules in the server's ruleChecks, and what closes
// what it opened, those it opened before one failed among them. Its control socket opens with the server (serve).
func openSite(space namespaceConfig, clock follow.Clock, ruleChecks chan struct{}, log func(line string)) (*site,
	[]func() error, error) {
	var closers []func() error
	p, err := readProfile(space.Profile)
	if err != nil {
		return nil, closers, fmt.Errorf("the profile is refused: %w", err)
	}
	store, err := blobstore.OpenDisk(filepath.Join(space.Store, "blobs"))
	if err != nil {
		return nil, closers, err
	}
	closers = append(closers, store.Close)
	indexDir := filepath.Join(space.Store, "index")
	if err := os.MkdirAll(indexDir, 0o700); err != nil {
		return nil, closers, err
	}
	index, err := blobstore.OpenIndex(store, journal.Options{Dir: indexDir, Name: "records", Log: log})
	if err != nil {
		return nil, closers, err
	}
	closers = append(closers, index.Close)
	drafts, err := spool.Open(space.Drafts)
	if err != nil {
		return nil, closers, err
	}
	closers = append(closers, drafts.Close)
	banned, err := banfile.OpenReader(space.Bans, reload.Options{Now: clock.Now, Log: log})
	if err != nil {
		return nil, closers, err
	}
	var relay relaylink.Link
	if space.Relay != nil {
		relay, err = space.Relay.Open(clock)
		if err != nil {
			return nil, closers, err
		}
	}
	s, err := newSite(p, siteParts{name: space.Name, hosts: space.Hosts, store: store, index: index, drafts: drafts,
		relay: relay, ruleChecks: ruleChecks, bans: banned.List, clock: clock, random: rand.Reader, log: log})
	return s, closers, err
}

// serve answers the namespaces' requests on the configuration's address, within its limits, and each namespace's
// control socket, and runs their clocks, until ctx ends; then it lets the requests it's answering finish, for up to
// shutdownWait, and returns. The HTTP server's own errors, which name clients' addresses, are only counted.
func serve(ctx context.Context, c serverConfig, list []blob.Namespace[*site], log func(line string)) error {
	sites, err := blob.NewNamespaces(list)
	if err != nil {
		return err
	}
	var running sync.WaitGroup
	defer running.Wait()
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	for index, space := range list {
		socket, err := listenControl(c.Namespaces[index].Control, space.Profile)
		if err != nil {
			return fmt.Errorf("namespace %s: the control socket: %w", space.Name, err)
		}
		running.Go(func() { _ = socket.Serve(ctx) })
	}
	httpErrors, err := counts.New("blob-server", []string{"http.errors"}, systemClock{}, log)
	if err != nil {
		return err
	}
	listener, err := net.Listen("tcp", c.Listen)
	if err != nil {
		return err
	}
	server := newHTTPServer(newHandler(sites, c.proxy()), c.Limits, largestBody(list),
		func() { httpErrors.Add("http.errors", 1) })
	running.Go(func() { httpErrors.Run(ctx) })
	for _, space := range list {
		running.Go(func() { space.Profile.run(ctx) })
	}
	shutDown := make(chan struct{})
	go func() {
		defer close(shutDown)
		<-ctx.Done()
		stopping, stopped := context.WithTimeout(context.Background(), shutdownWait)
		defer stopped()
		_ = server.Shutdown(stopping)
	}()
	log("serving")
	err = server.Serve(listener)
	cancel()
	<-shutDown
	if errors.Is(err, http.ErrServerClosed) {
		log("stopped")
		return nil
	}
	return err
}

// systemClock is the computer's own clock.
type systemClock struct{}

// Now is the computer's time.
func (systemClock) Now() time.Time { return time.Now() }

// After returns a channel that receives the time once d has passed.
func (systemClock) After(d time.Duration) <-chan time.Time { return time.After(d) }
