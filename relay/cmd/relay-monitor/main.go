// Command relay-monitor checks an instance's modules from outside, as the people who use them reach them, and tells
// the instance's operator when one stops doing what it should, and again when it's back, with package monitor. It
// reads what to check, where, and where its alerts go from the instance file:
//
//	relay-monitor -instance <file> -state <file> [-refusal <reason>] [-blob <sha256>] [-push <file>]
//
// The instance's canaries name the monitor's own key, which signs its canaries' events and logins and the alerts it
// sends by gift wrap, and the channel its alerts go by: a webhook, at the URL in one of the instance's secrets, with
// the credential in another when its service asks for one; or a gift wrap to the operator's key, published on the
// relay the instance names, which the operator reads private messages on. Each secret is read from its file with
// package keyfile.
//
// -state names the file the monitor keeps what it last told the operator of each canary in, as a told journal
// (monitor.ToldJournal), in a folder that must be there: so when it starts again, it tells what changed while it was
// stopped, such as a canary whose last alert said failing and that passes now.
//
// The other flags give what the instance's profiles and the operator's lists hold, which its file doesn't:
//   - -refusal: the reason the relay's policy refuses the instance's refused kind with, as a relay writes it, such
//     as "blocked: not on this relay [kinds]": required when the canaries name a refused kind;
//   - -blob: the SHA-256, as 64 lowercase hex digits, of a blob the blob server keeps for its canary to ask for:
//     required when people reach a blob server of the instance;
//   - -push: a file of the push relay's key and labels for each app it serves, by the app's name, as the apps' push
//     profiles give them: required when people reach a push relay of the instance.
//
// The -push file holds public values only: the ID and the X25519 public key of the push relay's key, and the labels.
//
//	{"v":1,"apps":{"<app>":{"keyID":<n>,"key":"<64 hex digits>","request":"<label>","answer":"<label>"}}}
//
// It runs a round of checks as it starts, and another each time the instance's interval has passed since the last
// ended, until SIGINT or SIGTERM stops it, once the alerts it's telling, if any, have gone or their time limit has
// passed. It writes to standard error each change of a canary's state and each alert that didn't go, in canaries' names
// and fixed words, never a key, a secret's value or what an event holds. It exits 0 once it's stopped, 1 when it can't
// start, such as for an instance whose canaries it can't make or whose alerts it can't send, and 2 for a command it
// can't run as given.
//
// Level: organism.
package main

import (
	"context"
	"crypto/rand"
	"crypto/tls"
	"encoding/hex"
	"errors"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/monitor"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/pushenv"
	"github.com/noidme-git/NamusKit/relay/seal"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/wrap"
	"github.com/noidme-git/NamusKit/relay/ws"
)

// usage says how the program is run.
const usage = "usage: relay-monitor -instance <file> -state <file> [-refusal <reason>] [-blob <sha256>] [-push <file>]"

// maxMessage is the longest message the monitor reads from a socket: far longer than any its canaries are sent.
const maxMessage = 1 << 16

// errUsage is a command run with what it can't take: its message says what.
type errUsage string

func (e errUsage) Error() string { return string(e) }

// network is how the program reaches an instance's modules: the TLS settings and the dialer of its sockets, and the
// transport of its HTTP requests. The zero network is the system's: its roots, its dialer and its transport.
type network struct {
	tls       *tls.Config
	dial      func(ctx context.Context, network, address string) (net.Conn, error)
	transport http.RoundTripper
}

func main() {
	os.Exit(serve(os.Args[1:], os.Stderr, network{}))
}

// serve runs the program with args, over reach, until SIGINT or SIGTERM stops it, and returns its exit status.
func serve(args []string, stderr io.Writer, reach network) int {
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()
	return run(ctx, args, stderr, reach)
}

// run runs the program with args, over reach, until ctx ends, and returns its exit status.
func run(ctx context.Context, args []string, stderr io.Writer, reach network) int {
	log := func(line string) { fmt.Fprintln(stderr, "relay-monitor: "+line) }
	watch, told, err := start(args, reach, log)
	var wrongUse errUsage
	switch {
	case errors.As(err, &wrongUse):
		fmt.Fprintf(stderr, "relay-monitor: %v\n%s\n", err, usage)
		return 2
	case err != nil:
		log(err.Error())
		return 1
	}
	_ = watch.Run(ctx) // it returns once ctx ends, with ctx's error
	_ = told.Close()   // each save was synced to the disk as it was made
	log("stopped")
	return 0
}

// flags are what the program's flags give.
type flags struct {
	instance, state, blob, push string
	refusal                     nostr.Reason
}

// readFlags reads the program's flags from args.
func readFlags(args []string) (flags, error) {
	var read flags
	var refusal string
	set := flag.NewFlagSet("relay-monitor", flag.ContinueOnError)
	set.SetOutput(io.Discard)
	set.StringVar(&read.instance, "instance", "", "the instance file")
	set.StringVar(&read.state, "state", "", "the file the monitor keeps what it told the operator in")
	set.StringVar(&refusal, "refusal", "", "the reason the relay refuses the instance's refused kind with")
	set.StringVar(&read.blob, "blob", "", "the SHA-256 of a blob the blob server keeps for its canary")
	set.StringVar(&read.push, "push", "", "the file of the push relay's key and labels for each app it serves")
	switch err := set.Parse(args); {
	case err != nil:
		return flags{}, errUsage(err.Error())
	case set.NArg() > 0:
		return flags{}, errUsage("an argument that isn't a flag")
	case read.instance == "":
		return flags{}, errUsage("-instance is required")
	case read.state == "":
		return flags{}, errUsage("-state is required")
	}
	if refusal != "" {
		reason, err := nostr.ParseReason(refusal)
		if err != nil {
			return flags{}, errUsage("-refusal isn't a reason as a relay writes one")
		}
		read.refusal = reason
	}
	return read, nil
}

// start makes the monitor of the instance args name, reaching its modules over reach and writing its lines to log,
// and gives it with the told journal it keeps what it told in, which the caller closes once the monitor stops.
func start(args []string, reach network, log func(string)) (*monitor.Monitor, *monitor.ToldJournal, error) {
	given, err := readFlags(args)
	if err != nil {
		return nil, nil, err
	}
	inst, err := readInstance(given.instance)
	if err != nil {
		return nil, nil, err
	}
	holder, err := monitorKey(inst)
	if err != nil {
		return nil, nil, err
	}
	push, err := readPush(given.push)
	if err != nil {
		return nil, nil, err
	}
	secrets := inst.Scope("", nil)
	setup := monitor.Setup{Signer: holder,
		Dial:      ws.DialOptions{Options: ws.Options{MaxMessage: maxMessage}, TLS: reach.tls, NetDial: reach.dial},
		Transport: reach.transport, Refusal: given.refusal, Blob: given.blob, Push: push,
		Mailbox: wrap.NewMailbox(holder, rand.Reader, time.Now, wrap.Options{}),
		Secret: func(secret config.Secret) ([]byte, error) {
			value, err := keyfile.Load(secrets, secret)
			return value.Bytes(), err
		}}
	canaries, err := monitor.ForInstance(inst, setup)
	if err != nil {
		return nil, nil, err
	}
	notifier, err := monitor.NotifierFor(inst, setup)
	if err != nil {
		return nil, nil, err
	}
	told, err := monitor.OpenToldJournal(given.state, log)
	if err != nil {
		return nil, nil, err
	}
	every := time.Duration(inst.Canaries.Every)
	watch, err := monitor.New(canaries, notifier, monitor.Options{Every: every, Told: told, Log: log})
	if err != nil {
		_ = told.Close()
		return nil, nil, err
	}
	log(fmt.Sprintf("checking %d canaries every %s", len(canaries), every))
	return watch, told, nil
}

// readInstance reads the instance file at path, whose canaries must name the monitor's key.
func readInstance(path string) (instance.Instance, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return instance.Instance{}, err
	}
	inst, err := instance.Parse(data)
	switch {
	case err != nil:
		return instance.Instance{}, fmt.Errorf("%s: %w", path, err)
	case inst.Canaries == nil:
		return instance.Instance{}, errors.New("the instance names no canaries")
	case inst.Canaries.Key == (config.Secret{}):
		return instance.Instance{}, errors.New("the instance's canaries name no key for the monitor")
	}
	return inst, nil
}

// monitorKey is the holder of the monitor's key, from the file of the secret inst's canaries name.
func monitorKey(inst instance.Instance) (*seal.LocalHolder, error) {
	key, err := keyfile.Load(inst.Scope("", nil), inst.Canaries.Key)
	if err != nil {
		return nil, fmt.Errorf("the monitor's key: %w", err)
	}
	text := key.Bytes()
	defer clear(text)
	holder, err := seal.NewLocalHolder(text, rand.Reader)
	if err != nil {
		return nil, fmt.Errorf("the monitor's key: %w", err)
	}
	return holder, nil
}

// pushList is the -push file: the push relay's key and labels for each app it serves, by the app's name.
type pushList struct {
	// V is the file's version: 1.
	V int `json:"v"`
	// Apps holds each app's key and labels.
	//
	// Bound: fixed, the push file's, read as the monitor starts.
	Apps map[string]pushApp `json:"apps"`
}

// pushApp is one app's key and labels in the -push file.
type pushApp struct {
	// KeyID is the ID of the push relay's key, which the app's requests name.
	KeyID uint8 `json:"keyID"`
	// Key is the push relay's X25519 public key, which the app's requests are sealed to.
	Key x25519Key `json:"key"`
	// Request is the label the app's push profile binds its requests to.
	Request string `json:"request"`
	// Answer is the label the app's push profile binds its answers to.
	Answer string `json:"answer"`
}

// The -push file's refusals beside strict's.
const (
	// unsupportedVersion is a "v" this program doesn't read.
	unsupportedVersion strict.Problem = `not a version this program reads: "v" is 1`
	// notAKey is a key that isn't written as 64 hex digits.
	notAKey strict.Problem = "not an X25519 public key: 64 hex digits"
)

// x25519Key is an X25519 public key, written as 64 hex digits.
type x25519Key [32]byte

// UnmarshalText reads the key, and refuses any other text with notAKey.
func (k *x25519Key) UnmarshalText(text []byte) error {
	if len(text) != hex.EncodedLen(len(k)) {
		return notAKey
	}
	if _, err := hex.Decode(k[:], text); err != nil {
		return notAKey
	}
	return nil
}

// readPush reads the -push file at path, as the push apps of a monitor's setup; nil when path is empty.
func readPush(path string) (map[string]monitor.PushApp, error) {
	if path == "" {
		return nil, nil
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var list pushList
	if err := strict.DecodeFile(data, &list); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	if list.V != 1 {
		return nil, fmt.Errorf("%s: %w", path, strict.Errors{{Path: "$.v", Problem: unsupportedVersion}})
	}
	apps := make(map[string]monitor.PushApp, len(list.Apps))
	for name, app := range list.Apps {
		apps[name] = monitor.PushApp{Key: pushenv.ServerKey{ID: app.KeyID, Key: app.Key},
			Labels: pushenv.Labels{Request: []byte(app.Request), Answer: []byte(app.Answer)}}
	}
	return apps, nil
}
