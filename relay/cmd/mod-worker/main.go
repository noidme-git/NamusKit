// Command mod-worker is a relay operator's moderation worker: it takes the reports people send the operator and the
// drafts the relay's own services write, opens a moderation case for each, answers the reporter, tells the staff as
// each case's clock comes due, and carries out what each case asks next and what the staff order. It reads one
// configuration file:
//
//	mod-worker -config <file>
//	mod-worker -config <file> -control -staff <member>
//
// The configuration names the instance file, whose moderation module gives the folder the worker keeps its stores
// in, its moderation profile and how long its cases' material and evidence are kept; the relay it follows and
// publishes to, on loopback, and the scan its stored events are read through; the command that changes the relay's
// store; the spool of drafts; the ban list; and, when given, the search relay's control socket, where the data-rights
// export route listens and the socket of the staff channel. The profile names the worker's keys, each by the secret
// whose file holds it: the operator's key, which signs and wraps its notices; the report key, a key of its own that
// people's devices wrap reports to; the audit key, which signs the case journal's checkpoints; and the sealed store's
// master key and the public half of its evidence key. A key file others than its owner may read is refused. It names
// the rota too, and the secrets of the webhook the clocks' alerts are posted to.
//
// It runs each plan, a hold's or a staff order's, step by step on its executor: it bans through the ban list,
// deletes from the relay's store, evicts from the search relay and moves the case itself; seals what a plan removes
// into the sealed store, for the law, sealed to the evidence key, and adds it to the case's evidence; publishes the
// operator's labels, and the deletions that withdraw them; and tells authors and reporters, privately, from the
// operator's key. A plan that needs a service it can't reach yet, the write policy's hold store, the blob server, the
// cache or the push relay, or search when the configuration gives no socket of its, the executor refuses whole, before
// anything of it runs, and staff read so in fixed words.
//
// A takedown or a rejection doesn't work out the listing's photos yet, so its plan holds no step for them, and nothing
// refuses it or says so: it's carried out, the case is decided, and the blob server still serves each photo whose hash
// isn't banned. A member of staff takes each out of service with a ban of its hash, as modctl's doc says.
//
// It follows the gift wraps made for the report key, the stored ones through the relay's scan, and takes each into its
// case with package intake: it answers the reporter at once from the operator's key, moves the case to acknowledged,
// runs the case's automatic hold with the executor, and last deletes the wrap from the relay's store. It takes the
// spool's drafts the same way, a pass every ten seconds. It follows the requests to vanish (NIP-62) the relay takes,
// the stored ones through the scan too, and carries each out with package rights: it opens the request's data-rights
// case, seals what the relay holds of the key for each open case about it, deletes the key's events, and the gift wraps
// to it, up to the request, from the relay's store, and decides the case. A request its plan refuses, one for another
// relay or one its key didn't sign, opens nothing; one it can't carry out yet, as on an instance whose write policy's
// hold store it can't read, stays open in the queue, for staff; and it counts each by how it ended. Each minute it
// scans the clocks of the cases awaiting a decision, and posts each warning, page and missed clock to the webhook, for
// whom the rota routes it to, journaling each it told, so none is told twice. As it starts and then each hour, it
// shreds the case material whose retention, and any legal hold on it, has ended, records each case whose material is
// all gone as shredded, and signs the case journal's last lines. It serves the export route on loopback, behind the
// operator's proxy, which alone reaches it from outside.
//
// It serves the staff channel on a Unix socket in a folder only its own user may use, so the channel needs no
// listening port: each connection is a member of staff's session, whose orders (package staff) it carries out as that
// member, recording each before it acts, and only those signed by the member's own key, whose npub the
// configuration lists under the member's identity, a key of their own for each member. With -control, the command is
// that session's bridge instead: it carries the session between its standard input and output and the socket, for the
// member -staff names, until the input ends, and starts no worker. The operator's SSH runs it as the forced command of
// each member's SSH key, so SSH carries the session and its configuration says whose it is. A key that may forward a
// port or a socket reaches the worker's socket itself, and opens a session that names any member, though it signs as
// none of them. So each member's line in the authorized_keys file of the account the worker runs under must still be
//
//	restrict,command="mod-worker -config <file> -control -staff <member>" <key>
//
// such as
//
//	restrict,command="mod-worker -config /etc/mod-worker/config.json -control -staff 7f3a" ssh-ed25519 AAAAC3Nza…
//
// where restrict turns off every forwarding and the terminal; an SSH older than restrict takes
// no-port-forwarding,no-agent-forwarding,no-X11-forwarding,no-pty in its place. DisableForwarding yes, in a Match
// block for that account, turns forwarding off for each of its keys whatever their options say; but not
// ForceCommand on that account, which replaces each key's command, so every session would name one member.
//
// Its counts are all it writes to standard error while its work goes right, an hour's at a time, each a number under a
// fixed name (package counts), so no line can tell when one person acted. What fails adds a line in words of its own,
// naming the part that failed: a loop, a step of a plan by its kind, a journal it mended. No line holds an event or
// its ID, a key, a ticket, what a report says, a contact, a member of staff, a client's network address or the
// webhook's URL; the export route's own errors, which name a client's address, are counted instead. It runs until
// it's interrupted or terminated, then exits 0; it exits 1 when it can't start, and 2 for a command line it doesn't
// take.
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
	"os"
	"os/signal"
	"sync"
	"syscall"
	"time"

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
	link, err := s.config.Relay.Open(clock)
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
	tally, err := newCounts(clock, log)
	if err != nil {
		return err
	}
	go tally.Run(ctx)
	o, err := openWorker(s, keys, parts{link: link, publisher: socketPublisher{url: s.config.Relay.URL,
		dial: s.config.Relay.DialOptions(clock), clock: clock, wait: publishWait}, store: store, notifier: alerts,
		clock: clock, random: rand.Reader, tally: tally, log: log})
	if err != nil {
		return err
	}
	defer o.close()
	var exports sync.WaitGroup
	defer exports.Wait()
	ctx, stop := context.WithCancel(ctx)
	defer stop()
	if c := s.config.Export; c != nil {
		handler, err := newExportHandler(o.rights, *c, clock.Now, rand.Reader, tally)
		if err != nil {
			return err
		}
		listener, err := net.Listen("tcp", c.Listen)
		if err != nil {
			return err
		}
		exports.Go(func() {
			if err := serveExports(ctx, listener, handler, tally); err != nil {
				log("mod-worker: the export route stopped serving")
			}
		})
	}
	return ignoreEnd(o.run(ctx, log))
}

// shutdownWait is how long the export route's server waits for the requests it's answering when the worker stops.
const shutdownWait = 10 * time.Second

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
