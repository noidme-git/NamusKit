// Command relay-policy is a relay's write-policy plugin, made of rules. For each event the relay receives, the relay
// writes one request on the plugin's standard input, a line of JSON, and reads one reply on its standard output before
// it stores the event or refuses it (package plugin). The plugin decides with the rules of one profile (package
// profile), on the facts it keeps in its state folder (package facts), one request at a time. A relay runs it as
//
//	relay-policy --profile <file> --state <folder> [--bans <file>] [--catalogue <file>] [--drafts <folder>]
//		[--max-facts <count>] [--max-held-bytes <count>]
//
// with these flags:
//
//   - --profile names the profile: the rules, in the order they run, and how the plugin answers. The list files its
//     rules name are beside it.
//   - --state names the folder the facts are kept in, which must be there already: what the rules count, such as when
//     the relay first took an event by each key, and the events held for review. Only one process may use a folder at
//     a time.
//   - --bans names the relay's ban file (package banfile), which the rules read as it changes: a ban counts from the
//     next event the relay asks about, since a takedown bans what it removes, then deletes it, and a copy sent again
//     before the ban counted would stay. Without it, the ban list is empty.
//   - --catalogue names the catalogue in force (package catalogue): the one the profile's catalogue and price rules
//     check listings against, and the one a quota counts a listing (NIP-99) in, in the category its topics name,
//     unless its status says it's sold or closed. A profile names no catalogue of its own. The catalogue in force only
//     moves forward while the plugin runs: a build takes it at the edition the last build took or a newer one, so an
//     older copy, sent again or restored, fails the build at its $.version, and the rules built with the newer keep
//     answering. As it starts, the plugin takes the file's edition. Without it, a profile with a catalogue or price
//     rule doesn't build, nor one with a quota's cap that binds only listings that take a slot in a category: a key's
//     live items in each, an item's edits a day or its renewals.
//   - --drafts names the spool folder (package spool) the moderation worker reads ticket drafts from, which the plugin
//     makes when it isn't there, and refuses when others than its owner may write to it. When a content rule flags an
//     event the chain accepts (package content), the plugin writes the rule's drafts there once the chain has recorded
//     the event: each names the event, its author, the rule and the field, never the event's text. A draft it can't
//     write it logs and counts as an error; the event stays accepted. Without it, the plugin takes no drafts, and a
//     profile whose content rule flags doesn't build.
//   - --max-facts and --max-held-bytes bound the facts (facts.Options' MaxFacts and MaxHeldBytes; without them,
//     facts.DefaultMaxFacts and facts.DefaultMaxHeldBytes). Past --max-facts, each key first seen, address kept and
//     tally counting one, the folder forgets the facts whose loss makes no rule looser, the keys it first saw longest
//     ago among them, so every key a writer makes up can't grow the facts without end, and the plugin goes on taking
//     what the chain accepts. --max-held-bytes is the most bytes of held events the folder keeps: once it keeps that
//     many, the plugin refuses each event the chain would hold, with the chain's failure, counted among its errors,
//     until a moderator decides on one or one lapses, and logs once as they fill and once as they have room again.
//
// It builds its rules from the profile, the list files the profile names and the catalogue, and builds them again
// when one of those files changes, appears or goes, as package reload looks at them: at most once a second, on its
// clock, as a request comes. A hangup (SIGHUP) has it build its rules, and read its ban file, again at the next
// request, whether their files changed or not, and never ends it. A build that fails leaves the rules it had
// answering, and logs why, once for each state the files are in; so an operator who takes a key off a list, or
// publishes a catalogue's next edition, sees it count within a second of the change, or from the next request when
// none comes sooner. A new build starts a rate's buckets full again, and its rules' refusals count under the counters
// named as the plugin started, those of a rule they didn't name with other rules'.
//
// It answers a line it can't read with a refusal, an error in the profile's failure words, as "error: the relay's
// write policy failed", and reads the next line as before; a line longer than maxLine it refuses unread. It answers a
// request of a type other than "new" in the same way, or leaves it unanswered when the profile says "otherTypes":
// "silent" (profile.Profile.AnswersOtherTypes).
//
// It keeps no client's address. The network a request came from, the /64 of an IPv6 address or an IPv4 address, is a
// keyed hash (ratelimit.Keyer) under a salt drawn as it starts and never written, so neither its facts nor its log
// can tie a count to an address, even once it has ended; a count a rule keeps for each network, such as a quota's new
// keys from one, starts again when the plugin does. It logs counts alone: each hour, how many events it accepted,
// held and refused, by the rule that refused them, and how many requests it failed to decide on (package counts);
// besides those, its rules and its ban list log each build that failed, by their file's name and the faults' JSON
// paths, while one that works writes no line; its facts and its ban list log what they recover from; and it logs why
// it couldn't write a ticket draft, none naming a key, an address or an event.
//
// The kit gives profiles to start from, in relay/templates/policy:
//
//   - private-mailbox.json, for a relay that keeps private messages: gift wraps (NIP-59, kind 1059) with one
//     recipient's key in a p tag and at most eight tags, dated up to three days back, as NIP-59 dates them, and
//     fifteen minutes ahead; ephemeral gift wraps (kind 21059) with that tag and at most an expiration within five
//     minutes, nothing else, each tag with one value, with 4 KiB of content, dated within a minute either way; DM relay
//     lists (NIP-17, kind 10050) of up to twenty tags and 4 KiB; and deletions (NIP-09, kind 5) that name an event, by
//     address only their author's own, with 1 KiB of reason. It asks no proof of work, reads no content, and gives each
//     refusal's rule in the rules' own words. Last, it lets the clients on one network write 60 events at once, then 3
//     a second, so an event an earlier rule refuses spends none of a network's tokens.
//   - public-listings.json, for a relay that keeps public listings (NIP-99, kind 30402) and what goes with them:
//     profiles (kind 0), deletions (kind 5), requests to vanish (NIP-62, kind 62), moderators' labels (NIP-32, kind
//     1985), block lists (NIP-51, kind 10000) and the operators' documents (kind 30078). Its notes mark the values a
//     relay picks for itself, and its lists folder holds the text screen its content rule reads and the key lists its
//     rules name, to fill in. It runs with --catalogue and --drafts.
//
// It exits 0 once the relay closes its input; 1 when it can't start, such as for a profile that doesn't build, whose
// faults it writes each at its JSON path, and when reading its input, writing its output or closing its facts fails;
// and 2 for a command line it can't take.
//
// --test-clock is for tests: the clock starts at its time, in RFC 3339, and moves on to each request's receivedAt
// that's later than it shows, so a test says when each decision is made by the requests it sends.
//
// Level: organism.
package main

import (
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/signal"
	"sync"
	"syscall"
	"time"

	"github.com/noidme-git/NamusKit/relay/reload"
)

// usage says how the program is run.
const usage = "usage: relay-policy --profile <file> --state <folder> [--bans <file>] [--catalogue <file>] " +
	"[--drafts <folder>] [--max-facts <count>] [--max-held-bytes <count>]"

// errUsage is a command line the program can't take: its message says what.
type errUsage string

func (e errUsage) Error() string { return string(e) }

// options are what the command line gives.
type options struct {
	profile, state, bans, catalogue, drafts string
	// maxFacts and maxHeldBytes bound the facts, as facts.Options' MaxFacts and MaxHeldBytes; zero for the
	// defaults.
	maxFacts, maxHeldBytes int
	// testClock is when the clock starts for a test, which then follows the requests; the zero Time for the
	// system's clock.
	testClock time.Time
}

func main() {
	os.Exit(run(os.Args[1:], os.Stdin, os.Stdout, os.Stderr, notifyHangups))
}

// notifyHangups registers c for the process's hangups (SIGHUP), so a hangup reaches the plugin's files instead of
// ending it, as it would by default.
func notifyHangups(c chan<- os.Signal) {
	signal.Notify(c, syscall.SIGHUP)
}

// run runs the plugin args describe, reading the relay's requests from in, writing its replies to out and its log
// to errs, and returns its exit status. notify registers each channel the plugin's files take hangups on: main's is
// notifyHangups.
func run(args []string, in io.Reader, out, errs io.Writer, notify func(c chan<- os.Signal)) int {
	o, err := parseOptions(args)
	if err != nil {
		fmt.Fprintln(errs, err)
		return 2
	}
	log := logTo(errs)
	p, err := start(o, log, notify)
	if err != nil {
		lines := []string{err.Error()}
		if fault, isFault := errors.AsType[fileFault](err); isFault {
			lines = fault.lines()
		}
		for _, line := range lines {
			log("relay-policy: " + line)
		}
		return 1
	}
	err = p.serve(in, out)
	if closed := p.stop(); err == nil {
		err = closed
	}
	if err != nil {
		log("relay-policy: " + reload.Describe(err).Error())
		return 1
	}
	return 0
}

// parseOptions reads the command line: --profile and --state, which it needs, and --bans, --catalogue, --drafts,
// --max-facts, --max-held-bytes and --test-clock, which it may give. A bound it gives is a count above zero.
func parseOptions(args []string) (options, error) {
	var o options
	var testClock string
	set := flag.NewFlagSet("relay-policy", flag.ContinueOnError)
	set.SetOutput(io.Discard)
	set.StringVar(&o.profile, "profile", "", "the profile")
	set.StringVar(&o.state, "state", "", "the folder of the facts")
	set.StringVar(&o.bans, "bans", "", "the relay's ban file")
	set.StringVar(&o.catalogue, "catalogue", "", "the catalogue in force")
	set.StringVar(&o.drafts, "drafts", "", "the spool folder of ticket drafts")
	set.IntVar(&o.maxFacts, "max-facts", 0, "how many facts the plugin keeps before it forgets some")
	set.IntVar(&o.maxHeldBytes, "max-held-bytes", 0, "the most bytes of held events the plugin keeps")
	set.StringVar(&testClock, "test-clock", "", "for tests: when the clock starts, in RFC 3339")
	if err := set.Parse(args); err != nil {
		return options{}, errUsage(usage)
	}
	if set.NArg() > 0 || o.profile == "" || o.state == "" {
		return options{}, errUsage(usage)
	}
	given := map[string]bool{}
	set.Visit(func(f *flag.Flag) { given[f.Name] = true })
	if given["max-facts"] && o.maxFacts <= 0 || given["max-held-bytes"] && o.maxHeldBytes <= 0 {
		return options{}, errUsage(usage)
	}
	if testClock != "" {
		at, err := time.Parse(time.RFC3339, testClock)
		if err != nil {
			return options{}, errUsage("relay-policy: --test-clock isn't a time in RFC 3339")
		}
		o.testClock = at
	}
	return o, nil
}

// logTo is a log that writes each line it's given to w, one at a time, as the plugin's facts, ban list and counts
// write from more than one goroutine.
func logTo(w io.Writer) func(line string) {
	var lock sync.Mutex
	return func(line string) {
		lock.Lock()
		defer lock.Unlock()
		fmt.Fprintln(w, line)
	}
}
