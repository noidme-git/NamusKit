package main

import (
	"cmp"
	"context"
	"crypto/rand"
	"errors"
	"flag"
	"fmt"
	"io"
	"math"
	"net"
	"net/netip"
	"os"
	"os/signal"
	"path/filepath"
	"slices"
	"sync"
	"syscall"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/counts"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// usage says how the command is run.
const usage = "usage: search-relay -instance <file> -control <socket> -bans <file> -relay-max-message <bytes> " +
	"(-scan <command> | -socket-only) [-client-address-header <name>]"

// host is what the command takes from the machine it runs on: its clock, the hangups that load the profile again, how
// it listens, and the random bytes it salts the read budget's keys with.
type host struct {
	clock   ws.Clock
	hangups <-chan os.Signal
	listen  func(network, address string) (net.Listener, error)
	random  io.Reader
}

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	hangups := make(chan os.Signal, 1)
	signal.Notify(hangups, syscall.SIGHUP)
	code := run(ctx, os.Args[1:], os.Stderr, host{clock: systemClock{}, hangups: hangups, listen: net.Listen,
		random: rand.Reader})
	stop()
	os.Exit(code)
}

// run serves the search relay of the instance args name, on h, until ctx ends, logging to stderr, and returns the
// exit status: 0 once it has stopped, 1 for an instance, a profile or a file it refuses, an index that can't hold
// what its relay holds, or a server or a control socket that fails, and 2 for arguments it doesn't take.
func run(ctx context.Context, args []string, stderr io.Writer, h host) int {
	var lock sync.Mutex
	log := func(line string) {
		lock.Lock()
		defer lock.Unlock()
		_, _ = fmt.Fprintln(stderr, "search-relay: "+line)
	}
	given, err := readFlags(args)
	if err != nil {
		log(err.Error())
		_, _ = fmt.Fprintln(stderr, usage)
		return 2
	}
	if err := given.serve(ctx, h, log); err != nil {
		log(err.Error())
		return 1
	}
	return 0
}

// setup is what the command is given to run: the instance file, and what the search relay shares with its relay.
type setup struct {
	// instance is the instance file's path.
	instance string
	// control is the path of the control socket the relay's moderation and monitor reach the search relay on.
	control string
	// bans is the relay's ban list's file.
	bans string
	// maxMessage is the relay's max_message_length, in bytes: the longest message a read over its socket takes, and
	// the longest line its scan prints.
	maxMessage int64
	// scan is the command that prints the relay's stored events, newest first, one event's JSON on each line, as
	// package follow's ScanSource runs it: the binary's absolute path, then the arguments it takes before the filter;
	// nil for a relay read over its socket alone, which caps what a read gives, so a second an author dated more
	// events into than a read gives is read short.
	scan []string
	// clientHeader is the header the relay's front, the gate or the tunnel that brings each client to the search
	// relay on the host, gives the client's address in, in place of any a client sent; "" for a front that gives
	// none, when every client comes from the host's own address.
	clientHeader string
}

// readFlags reads what args give the command: -instance, -control, -bans and -relay-max-message, each required;
// -scan, a JSON list, or -socket-only, one of them; and -client-address-header, an HTTP field's name, or none.
func readFlags(args []string) (setup, error) {
	set := flag.NewFlagSet("search-relay", flag.ContinueOnError)
	set.SetOutput(io.Discard)
	var given setup
	var scan string
	var socketOnly bool
	set.StringVar(&given.instance, "instance", "", "the instance file")
	set.StringVar(&given.control, "control", "", "the control socket's path")
	set.StringVar(&given.bans, "bans", "", "the relay's ban list's file")
	set.Int64Var(&given.maxMessage, "relay-max-message", 0, "the relay's max_message_length, in bytes")
	set.StringVar(&scan, "scan", "", "the relay's scan: a JSON list of its binary's absolute path and its arguments")
	set.BoolVar(&socketOnly, "socket-only", false, "read the relay's stored events over its socket: it has no scan")
	set.StringVar(&given.clientHeader, "client-address-header", "", "the header the relay's front gives each "+
		"client's address in")
	switch err := set.Parse(args); {
	case err != nil:
		return setup{}, err
	case set.NArg() > 0:
		return setup{}, errors.New("an argument that isn't a flag")
	case given.instance == "":
		return setup{}, errors.New("-instance is required")
	case given.control == "":
		return setup{}, errors.New("-control is required")
	case given.bans == "":
		return setup{}, errors.New("-bans is required")
	case given.maxMessage <= 0:
		return setup{}, errors.New("-relay-max-message is required: the relay's max_message_length, in bytes")
	case scan == "" && !socketOnly:
		return setup{}, errors.New("-scan is required, unless -socket-only says the relay has none")
	case scan != "" && socketOnly:
		return setup{}, errors.New("-scan and -socket-only together: a relay with a scan is read through it")
	case given.clientHeader != "" && !isFieldName(given.clientHeader):
		return setup{}, errors.New("-client-address-header is a header's name: letters, digits and " +
			fieldNameMarks)
	case socketOnly:
		return given, nil
	}
	if err := strict.Decode([]byte(scan), &given.scan); err != nil || len(given.scan) == 0 ||
		!filepath.IsAbs(given.scan[0]) {
		return setup{}, errors.New("-scan is a JSON list: the scan's binary, by its absolute path, then its arguments")
	}
	return given, nil
}

// serve runs the search relay given names, on h: it opens its instance, its profile, the ban list and the control
// socket, follows the relay until it has read every listing the relay holds, and then serves until ctx ends, within
// its profile's read budget. It returns nil once it has stopped, or what refused or stopped it, logging the rest to
// log.
func (given setup) serve(ctx context.Context, h host, log func(line string)) error {
	held, module, relayPort, err := openStore(given.instance, h, log)
	if err != nil {
		return err
	}
	keyer, err := ratelimit.NewKeyer(h.random)
	if err != nil {
		return err
	}
	banned, err := banfile.OpenReader(given.bans, reload.Options{Now: h.clock.Now, Log: log})
	if err != nil {
		return fmt.Errorf("the ban list is refused: %w", err)
	}
	live, stored, err := given.sources("ws://"+loopback(relayPort)+"/", h.clock)
	if err != nil {
		return err
	}
	counted, err := counts.New("counts", counterNames(), h.clock, log)
	if err != nil {
		return err
	}
	m, err := newMirror(held, live, stored, banned.List, h.clock, counted.Add, log)
	if err != nil {
		return err
	}
	controlSocket, err := control.Listen(given.control, m.mux(), control.Options{After: h.clock.After})
	if err != nil {
		return fmt.Errorf("the control socket is refused: %w", err)
	}
	var running sync.WaitGroup
	defer running.Wait()
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	followed, controlled := make(chan error, 1), make(chan error, 1)
	running.Go(func() { followed <- m.run(ctx) })
	running.Go(func() { controlled <- controlSocket.Serve(ctx) })
	running.Go(func() { m.keepReconciled(ctx) })
	running.Go(func() { counted.Run(ctx) })
	select {
	case <-m.live:
	case err := <-followed:
		if ctx.Err() != nil {
			return nil // stopped before the first backfill ended
		}
		return err
	case err := <-controlled:
		return controlFailed(ctx, err)
	}
	listener, err := h.listen("tcp", loopback(module.Port))
	if err != nil {
		return err
	}
	s := &server{store: held, route: "/", clock: h.clock, log: log, count: counted.Add,
		budgets: newBudgets(keyer, h.clock.Now, given.clientHeader != ""), clientHeader: given.clientHeader}
	if module.Route != nil {
		s.route = module.Route.Path
	}
	if given.clientHeader == "" {
		log("every client comes from the host's own address, as no -client-address-header names the header the " +
			"relay's front gives their addresses in: the budgets per network and site are off")
	}
	served := make(chan error, 1)
	running.Go(func() { served <- serve(ctx, listener, s) })
	select {
	case err := <-served:
		if err != nil {
			return fmt.Errorf("the server failed: %w", err)
		}
		return nil
	case err := <-controlled:
		cancel()
		if served := <-served; served != nil {
			return fmt.Errorf("the server failed: %w", served)
		}
		return controlFailed(ctx, err)
	}
}

// controlFailed is the fault of a control socket whose Serve returned err: none once ctx has ended, as it stops
// then, and else what failed, as the relay's moderation can't reach the relay any more.
func controlFailed(ctx context.Context, err error) error {
	if ctx.Err() != nil && err == nil {
		return nil
	}
	return fmt.Errorf("the control socket failed: %w", cmp.Or(err, errors.New("it stopped")))
}

// sources are the relay's socket at url, which a follower reads what arrives from, and its scan, which it reads the
// relay's stored events through, or none for a relay read over its socket alone; each reads events up to the
// relay's max message, on clock.
func (given setup) sources(url string, clock follow.Clock) (live, stored follow.Source, err error) {
	socket, err := follow.NewSocketSource(url, follow.SocketOptions{Dial: ws.DialOptions{
		Options: ws.Options{MaxMessage: given.maxMessage, Clock: clock}}})
	if err != nil {
		return nil, nil, err
	}
	if given.scan == nil {
		return socket, nil, nil
	}
	scan, err := follow.NewScanSource(given.scan, follow.ScanOptions{MaxLine: int(min(given.maxMessage, math.MaxInt))})
	if err != nil {
		return nil, nil, err
	}
	return socket, scan, nil
}

// loopback is the address of port on the host's IPv4 loopback address, which nothing but the host reaches: where the
// search relay listens, and where its relay does. An instance's port is one TCP has.
func loopback(port int) string {
	return netip.AddrPortFrom(netip.AddrFrom4([4]byte{127, 0, 0, 1}), uint16(port)).String()
}

// openStore reads the instance file at path, and the profile of its search relay, beside it, which h's hangups and
// clock keep current (package reload); and gives the store the relay serves from, the instance's search module, and
// the port of the relay it follows.
func openStore(path string, h host, log func(line string)) (*store, instance.Module, int, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, instance.Module{}, 0, err
	}
	inst, err := instance.Parse(data)
	if err != nil {
		return nil, instance.Module{}, 0, fmt.Errorf("the instance is refused: %w", err)
	}
	at := slices.IndexFunc(inst.Modules, func(m instance.Module) bool { return m.Module == instance.Search })
	if at < 0 {
		return nil, instance.Module{}, 0, errors.New("the instance runs no search relay")
	}
	relay := slices.IndexFunc(inst.Modules, func(m instance.Module) bool { return m.Module == instance.Relay })
	if relay < 0 {
		return nil, instance.Module{}, 0, errors.New("the instance runs no relay for its search relay to follow")
	}
	module := inst.Modules[at]
	folder := filepath.Dir(path)
	o := opener{files: os.DirFS(folder), scope: inst.Scope(module.Profile, nil), about: module.NIP11,
		now: h.clock.Now}
	profiles, err := reload.Open(filepath.Join(folder, filepath.FromSlash(module.Profile)), o.load,
		reload.Options{Now: h.clock.Now, Signals: h.hangups, Log: log})
	if err != nil {
		return nil, instance.Module{}, 0, fmt.Errorf("the profile is refused: %w", err)
	}
	held, err := newStore(profiles.Value, h.clock.Now, log)
	return held, module, inst.Modules[relay].Port, err
}

// systemClock is the computer's own clock.
type systemClock struct{}

// Now is the computer's time.
func (systemClock) Now() time.Time { return time.Now() }

// After returns a channel that receives the time once d has passed.
func (systemClock) After(d time.Duration) <-chan time.Time { return time.After(d) }
