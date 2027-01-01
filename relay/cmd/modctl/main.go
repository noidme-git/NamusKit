// Command modctl is a member of staff's command line for the moderation worker's staff channel (package staff), run on
// the member's own machine: it lists the cases awaiting a decision, shows one, and gives the worker the member's
// orders, each signed with the member's own key, which never leaves the machine:
//
//	modctl -config <file> queue [-state <state>] [-class <class>] [-queue <queue>]...
//	modctl -config <file> show [-show] <ticket>
//	modctl -config <file> approve <ticket>
//	modctl -config <file> reject <ticket> <reason>
//	modctl -config <file> takedown [-ban-author] <ticket> <reason>
//	modctl -config <file> ban <ticket> <type> <value> <reason>
//	modctl -config <file> vanish <request>
//	modctl -config <file> ticket (-to <state> | -queue <queue>) <ticket>
//	modctl -config <file> evidence open -out <file> <ticket> <ref>
//
// A ticket is a case's ticket number, as a person may type it (cases.ParseTicketNumber), and a reason is a reason id
// the operator's catalogue gives. reject, takedown and ban each need one: every order that removes or bans gives its
// reason, which the worker records beside the member who gave it. ban's type is one of key, network, address, event,
// hash and device, and its value is written as the ban list writes it. vanish carries out a request to vanish
// (NIP-62), the signed event the file request holds. ticket moves a case to a state, or refers it to a staff queue,
// "" for the general queue. evidence open writes one piece of a case's evidence to a new file, which only its owner
// may read: material the worker opens itself, or a record sealed to the evidence key, which it opens here, with the
// key's private half.
//
// A takedown, or a rejection, doesn't remove the listing's photos yet, and its answer doesn't say so: they stay on the
// blob server, at their links, until each is banned by its hash, for the same case:
//
//	modctl -config <file> ban <ticket> hash <sha256> <reason>
//
// The ban takes the photo out of service, for every listing that shows it, and refuses it if it's sent again; it
// doesn't delete the stored file. The hash is the 64 hex digits in the photo's link, so note the links before the
// takedown, after which the relay serves the listing no more.
//
// The configuration is a JSON file, read strictly, which names files and holds no key:
//
//	{
//	  "v": 1,
//	  "ssh": ["/usr/bin/ssh", "-T", "staff@mod.example.org"],
//	  "key": "member.key",
//	  "evidence": "/media/offline/evidence.key"
//	}
//
// ssh is the command that opens a session with the worker: the ssh program, by its absolute path, then its
// arguments, the worker's host among them. The worker's account runs mod-worker's bridge as the forced command of the
// member's SSH key, so the command names none, and SSH says whose the session is. key is the file that holds the
// member's signing key, 64 hex digits or an nsec, whose npub the worker's configuration lists under the member: a key
// for that worker alone, as a request names no worker (package staff). evidence is the file that holds the evidence
// key's private half, 64 hex digits, for evidence open, kept off the server. Each is a file only its owner may read
// (package keyfile), beside the configuration when its path is relative. Neither key is ever sent.
//
// A command opens its session only once its request passes the protocol's rules and is signed: one the protocol
// refuses, such as a takedown with no reason, it refuses in the protocol's words, and sends nothing.
//
// It writes what was done to standard output: ticket numbers and evidence references as the commands take them, and
// every value that names a person or what they posted (a key, an event, an address, a device or a blob) as <id:…>, a
// keyed hash, the same for the same value within one run and unlinkable to the next run's. show -show, which names
// the one case it shows, writes that case's values as they are, each quoted, as Go quotes text, when it holds a
// character that doesn't print, such as a terminal's control codes in an address's d tag, so none acts on the
// member's terminal. It writes no value to standard error, where ssh writes its own words. It exits 0 when it's
// done, 1 when it fails or the worker refuses, and 2 for a command it can't run as given.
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
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/staff"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// usage says how the command is run.
const usage = `usage:
  modctl -config <file> queue [-state <state>] [-class <class>] [-queue <queue>]...
  modctl -config <file> show [-show] <ticket>
  modctl -config <file> approve <ticket>
  modctl -config <file> reject <ticket> <reason>
  modctl -config <file> takedown [-ban-author] <ticket> <reason>
  modctl -config <file> ban <ticket> <type> <value> <reason>
  modctl -config <file> vanish <request>
  modctl -config <file> ticket (-to <state> | -queue <queue>) <ticket>
  modctl -config <file> evidence open -out <file> <ticket> <ref>`

// errUsage is a command line the command can't run as given: its message says what's wrong.
type errUsage string

// Error gives what's wrong.
func (e errUsage) Error() string { return string(e) }

// world is what a run reaches beyond its command line: the time each request is made at, the randomness its hashes
// are keyed with, the worker, by the sessions dial opens, and the member's key, held by the holder holder makes from
// its file's bytes.
type world struct {
	now    func() time.Time
	random io.Reader
	dial   dialer
	holder func(key keyfile.Key) (seal.KeyHolder, error)
}

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	status := run(ctx, os.Args[1:], os.Stdout, os.Stderr, world{now: time.Now, random: rand.Reader,
		dial: sshDial(os.Stderr), holder: localHolder})
	stop()
	os.Exit(status)
}

// run runs the command args give, in w, and returns its exit status.
func run(ctx context.Context, args []string, stdout, stderr io.Writer, w world) int {
	err := runCommand(ctx, args, stdout, w)
	_, isUsage := errors.AsType[errUsage](err)
	switch {
	case isUsage:
		fmt.Fprintf(stderr, "modctl: %v\n%s\n", err, usage)
		return 2
	case err != nil:
		fmt.Fprintf(stderr, "modctl: %v\n", err)
		return 1
	}
	return 0
}

// runCommand reads the command line, then the configuration -config names and the member's key, and runs the
// command's order over a session that opens as its first request goes. A request the client refuses itself, before
// it's signed, comes back as a usage error.
func runCommand(ctx context.Context, args []string, stdout io.Writer, w world) error {
	set := flag.NewFlagSet("modctl", flag.ContinueOnError)
	set.SetOutput(io.Discard)
	path := set.String("config", "", "the configuration file")
	if err := set.Parse(args); err != nil {
		return errUsage(err.Error())
	}
	switch {
	case *path == "":
		return errUsage("-config is required")
	case set.NArg() == 0:
		return errUsage("no command")
	}
	name, o, err := parse(set.Args())
	if err != nil {
		return err
	}
	c, err := readConfig(*path)
	if err != nil {
		return fmt.Errorf("%s: %w", *path, err)
	}
	key, err := keyfile.LoadFile(c.Key)
	if err != nil {
		return fmt.Errorf("the member's key: %w", err)
	}
	holder, err := w.holder(key)
	if err != nil {
		return fmt.Errorf("the member's key: %w", err)
	}
	session := &lazySession{open: func() (io.ReadWriteCloser, error) { return w.dial(ctx, c.SSH) }}
	err = o(ctx, c, staff.NewClient(session, session, holder, w.now), stdout, w)
	// How the session ended tells why an order failed; an order the worker answered stands, however it ended.
	if closeErr := session.Close(); err != nil && closeErr != nil {
		err = fmt.Errorf("%w (the session's end: %w)", err, closeErr)
	}
	// The client gives the refusals of a request it refused itself, before signing or sending it, as they are: a
	// command it can't run as given.
	if refusals, isRefusals := err.(strict.Errors); isRefusals {
		return errUsage(name + ": " + refusals.Error())
	}
	if err != nil {
		return fmt.Errorf("%s: %w", name, err)
	}
	return nil
}
