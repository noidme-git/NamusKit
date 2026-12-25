package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"net/netip"
	"os"
	"os/signal"
	"path/filepath"
	"slices"
	"sync"
	"syscall"
	"time"

	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// usage says how the command is run.
const usage = "usage: search-relay -instance <file>"

// host is what the command takes from the machine it runs on: its clock, the hangups that load the profile again,
// and how it listens.
type host struct {
	clock   ws.Clock
	hangups <-chan os.Signal
	listen  func(network, address string) (net.Listener, error)
}

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	hangups := make(chan os.Signal, 1)
	signal.Notify(hangups, syscall.SIGHUP)
	code := run(ctx, os.Args[1:], os.Stderr, host{clock: systemClock{}, hangups: hangups, listen: net.Listen})
	stop()
	os.Exit(code)
}

// run serves the search relay of the instance args name, on h, until ctx ends, logging to stderr, and returns the
// exit status: 0 once it has stopped, 1 for an instance or a profile it refuses or a server that fails, and 2 for
// arguments it doesn't take.
func run(ctx context.Context, args []string, stderr io.Writer, h host) int {
	var lock sync.Mutex
	log := func(line string) {
		lock.Lock()
		defer lock.Unlock()
		_, _ = fmt.Fprintln(stderr, "search-relay: "+line)
	}
	path, err := readFlags(args)
	if err != nil {
		log(err.Error())
		_, _ = fmt.Fprintln(stderr, usage)
		return 2
	}
	held, module, err := openStore(path, h, log)
	if err != nil {
		log(err.Error())
		return 1
	}
	listener, err := h.listen("tcp", loopback(module.Port))
	if err != nil {
		log(err.Error())
		return 1
	}
	route := "/"
	if module.Route != nil {
		route = module.Route.Path
	}
	if err := serve(ctx, listener, held, route, h.clock, log); err != nil {
		log("the server failed: " + err.Error())
		return 1
	}
	return 0
}

// loopback is the address the relay listens on: port, on the host's IPv4 loopback address, which nothing but the
// host reaches. An instance's port is one TCP has.
func loopback(port int) string {
	return netip.AddrPortFrom(netip.AddrFrom4([4]byte{127, 0, 0, 1}), uint16(port)).String()
}

// readFlags reads the instance file's path from args.
func readFlags(args []string) (string, error) {
	set := flag.NewFlagSet("search-relay", flag.ContinueOnError)
	set.SetOutput(io.Discard)
	path := set.String("instance", "", "the instance file")
	switch err := set.Parse(args); {
	case err != nil:
		return "", err
	case set.NArg() > 0:
		return "", errors.New("an argument that isn't a flag")
	case *path == "":
		return "", errors.New("-instance is required")
	}
	return *path, nil
}

// openStore reads the instance file at path, and the profile of its search relay, beside it, which h's hangups and
// clock keep current (package reload); and gives the store the relay serves from, and the instance's search module.
func openStore(path string, h host, log func(line string)) (*store, instance.Module, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, instance.Module{}, err
	}
	inst, err := instance.Parse(data)
	if err != nil {
		return nil, instance.Module{}, fmt.Errorf("the instance is refused: %w", err)
	}
	at := slices.IndexFunc(inst.Modules, func(m instance.Module) bool { return m.Module == instance.Search })
	if at < 0 {
		return nil, instance.Module{}, errors.New("the instance runs no search relay")
	}
	module := inst.Modules[at]
	folder := filepath.Dir(path)
	o := opener{files: os.DirFS(folder), scope: inst.Scope(module.Profile, nil), about: module.NIP11,
		now: h.clock.Now}
	profiles, err := reload.Open(filepath.Join(folder, filepath.FromSlash(module.Profile)), o.load,
		reload.Options{Now: h.clock.Now, Signals: h.hangups, Log: log})
	if err != nil {
		return nil, instance.Module{}, fmt.Errorf("the profile is refused: %w", err)
	}
	held, err := newStore(profiles.Value, h.clock.Now, log)
	return held, module, err
}

// systemClock is the computer's own clock.
type systemClock struct{}

// Now is the computer's time.
func (systemClock) Now() time.Time { return time.Now() }

// After returns a channel that receives the time once d has passed.
func (systemClock) After(d time.Duration) <-chan time.Time { return time.After(d) }
