package main

import (
	"bufio"
	"context"
	"crypto/rand"
	"errors"
	"io"
	"os"
	"path/filepath"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/counts"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/facts"
	"github.com/noidme-git/NamusKit/relay/policy/plugin"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/spool"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// maxLine is the longest request line the plugin reads, in bytes: far longer than any event a relay takes, so a
// longer line is no request of the relay's.
const maxLine = 1 << 20

// The counters of the plugin's hourly line, beside one for the refusals of each of its rules ("refused." and the
// rule's ID).
const (
	countAccepted = "accepted"
	countHeld     = "held"
	// countRefusedOther counts the refusals of the rules with no counter of their own: those whose IDs can't name a
	// counter (counts.IsName), and those past the most counters a line holds. Its underscore is in no rule's ID
	// (chain.BadRuleID), so no rule's counter takes its name.
	countRefusedOther = "refused.other_rules"
	// countErrors counts the requests the plugin failed to decide on: a line it can't read, a request of another
	// type, a rule's failure, an event the chain holds that it refused as its facts were full for it; each rule that
	// failed as it recorded what an event teaches; and each ticket draft it couldn't write.
	countErrors = "errors"
)

// networkClass is the class of the keys the plugin names a network by. Only a key's scope and ID go into its hash,
// so the class names what the key is for, and changes no network's name.
const networkClass ratelimit.Class = "source"

// policyPlugin is the plugin, started: the profile it decides with, kept current as its files change, the facts it
// decides on, how it names networks and counts and logs what it does, and where the ticket drafts its rules open go.
type policyPlugin struct {
	rules  *reload.File[*builtProfile]
	store  *facts.Store
	keyer  ratelimit.Keyer
	clock  clock
	counts *counts.Counts
	log    func(line string)
	// Bound: fixed, a counter for each rule of the profile's first build.
	refused       map[string]string // the counter of each rule's refusals, by the rule's ID, from the first build
	full          bool              // whether the facts were full for an event the chain holds, when last asked
	tray          *draftTray        // the drafts the rules opened for the event decided last; nil without --drafts
	drafts        *spool.Spool      // the spool of --drafts, which the drafts are written to; nil without it
	stopCounts    context.CancelFunc
	countsStopped chan struct{}
}

// start starts the plugin o describes, logging to log: it builds the profile from its files (ruleFiles) and opens
// the ban file, keeping both current, each with hangups of its own that notify registers, opens the facts and the
// spool its rules' ticket drafts go to, if it takes them, and starts the counts. Its error names the flag of what it
// couldn't start with, as a fileFault when it's a file's.
func start(o options, log func(line string), notify func(c chan<- os.Signal)) (*policyPlugin, error) {
	var now clock = systemClock{}
	if !o.testClock.IsZero() {
		now = newRequestClock(o.testClock)
	}
	build := &ruleFiles{profile: o.profile, catalogue: o.catalogue}
	var tray *draftTray
	if o.drafts != "" {
		tray = &draftTray{}
		build.drafts = tray.open
	}
	rules, err := reload.OpenFiles(filepath.Base(o.profile), build.load,
		reload.Options{Now: now.Now, Signals: hangups(notify), Log: log})
	if err != nil {
		return nil, err
	}
	var banList *banfile.Reader
	if o.bans != "" {
		// Each event looks at the file, a stat, not one a second: see --bans in the command's doc.
		banList, err = banfile.OpenReader(o.bans, reload.Options{Now: now.Now, Every: time.Nanosecond,
			Signals: hangups(notify), Log: log})
		if err != nil {
			return nil, fileFault{flag: "--bans", err: reload.Describe(err)}
		}
	}
	store, err := facts.Open(facts.Options{Dir: o.state, Now: now.Now, Bans: banList, Log: log, MaxFacts: o.maxFacts,
		MaxHeldBytes: o.maxHeldBytes})
	if err != nil {
		return nil, fileFault{flag: "--state", err: reload.Describe(err)}
	}
	keyer, err := ratelimit.NewKeyer(rand.Reader)
	if err != nil {
		store.Close()
		return nil, err
	}
	names, refused := countNames(rules.Value().chain.RuleIDs())
	hourly, err := counts.New("relay-policy", names, now, log)
	if err != nil {
		store.Close()
		return nil, err // the names are the plugin's own, and counts.IsName passed each
	}
	var drafts *spool.Spool
	if o.drafts != "" {
		if drafts, err = spool.Open(o.drafts); err != nil {
			store.Close()
			return nil, fileFault{flag: "--drafts", err: reload.Describe(err)}
		}
	}
	p := &policyPlugin{rules: rules, store: store, keyer: keyer, clock: now, counts: hourly, log: log,
		refused: refused, tray: tray, drafts: drafts, countsStopped: make(chan struct{})}
	var running context.Context
	running, p.stopCounts = context.WithCancel(context.Background())
	go func() {
		defer close(p.countsStopped)
		defer now.stop()
		hourly.Run(running)
	}()
	now.ready()
	return p, nil
}

// hangups is a channel of its own for the hangups notify passes on, as each file a reload.File keeps current takes the
// signals of one.
func hangups(notify func(c chan<- os.Signal)) <-chan os.Signal {
	c := make(chan os.Signal, 1)
	notify(c)
	return c
}

// countNames are the names of the plugin's counters, for a chain of rules by ids: what it accepted and held, then
// the refusals of each rule whose ID can name a counter, as many as a line holds, and of every other rule, and its
// errors. refused gives each counted rule's counter by its ID.
func countNames(ids []string) (names []string, refused map[string]string) {
	names = []string{countAccepted, countHeld}
	refused = make(map[string]string, len(ids))
	for _, id := range ids {
		name := "refused." + id
		if counts.IsName(name) && len(names) < counts.MaxNames-2 {
			names = append(names, name)
			refused[id] = name
		}
	}
	return append(names, countRefusedOther, countErrors), refused
}

// stop stops the plugin's counts, and closes its facts and its spool, returning the first error closing them.
func (p *policyPlugin) stop() error {
	p.stopCounts()
	<-p.countsStopped
	err := p.store.Close()
	if p.drafts != nil {
		if closed := p.drafts.Close(); err == nil {
			err = closed
		}
	}
	return err
}

// serve answers the relay's requests on in, a line each, writing each reply to out, until in ends. It returns an
// error reading in or writing out.
func (p *policyPlugin) serve(in io.Reader, out io.Writer) error {
	lines := bufio.NewReaderSize(in, maxLine+1)
	for {
		line, tooLong, err := readLine(lines)
		var reply []byte
		switch {
		case errors.Is(err, io.EOF):
			return nil
		case err != nil:
			return err
		case tooLong:
			p.counts.Add(countErrors, 1)
			reply = plugin.Reply("", p.rules.Value().chain.Failure())
		default:
			reply = p.answer(line)
		}
		if reply == nil {
			continue
		}
		if _, err := out.Write(reply); err != nil {
			return err
		}
	}
}

// readLine reads the next line of lines, with its newline. A line longer than maxLine is read to its end and given
// unread, as tooLong; a last line without its newline is a line; io.EOF ends the lines.
func readLine(lines *bufio.Reader) (line []byte, tooLong bool, err error) {
	line, err = lines.ReadSlice('\n')
	switch {
	case err == nil:
		return line, false, nil
	case errors.Is(err, bufio.ErrBufferFull):
		for errors.Is(err, bufio.ErrBufferFull) {
			_, err = lines.ReadSlice('\n')
		}
		if err != nil && !errors.Is(err, io.EOF) {
			return nil, false, err
		}
		return nil, true, nil
	case errors.Is(err, io.EOF) && len(line) > 0:
		return line, false, nil
	}
	return nil, false, err
}

// answer is the reply to the request line gives, from the profile as its files are at the request's time: the chain's
// decision about its event, which the chain then records in the facts, as the plugin then writes the ticket drafts
// its rules opened as they recorded it; the chain's failure, for a line that isn't a request the plugin reads, and for
// an event the chain holds while the facts are full for it; and nil, for no reply, for a request of another type when
// the profile leaves those unanswered.
func (p *policyPlugin) answer(line []byte) []byte {
	request, err := plugin.ParseRequest(line)
	if err != nil {
		current := p.rules.Value()
		p.counts.Add(countErrors, 1)
		if isOtherType(err) && !current.answersOtherTypes {
			return nil
		}
		return plugin.Reply(plugin.EventID(line), current.chain.Failure())
	}
	p.clock.see(request.Received)
	current := p.rules.Value()
	in := policy.Input{Event: request.Event, Raw: request.Raw, Source: p.source(request),
		Received: request.Received, Now: p.clock.Now()}
	decision := current.chain.Decide(in, p.store)
	if p.isFull(decision) {
		p.counts.Add(countErrors, 1)
		return plugin.Reply(request.Event.ID, current.chain.Failure())
	}
	failed := current.chain.Commit(in, decision, p.store)
	p.count(decision, len(failed)+p.writeDrafts())
	return plugin.Reply(request.Event.ID, decision.Verdict)
}

// isFull reports whether the facts have no room for what the chain would record of decision: an event it holds, and
// that the relay doesn't hold already (facts.Store.Full). An event the chain accepts always has room, as the facts
// make room for what it adds. It logs as the facts fill for the events the chain holds, and as they have room for
// them again.
func (p *policyPlugin) isFull(decision chain.Decision) bool {
	if decision.Resent || decision.Action != policy.Hold {
		return false
	}
	full := p.store.Full()
	switch {
	case full && !p.full:
		p.log("relay-policy: the facts are full for the events the chain holds: refusing them")
	case !full && p.full:
		p.log("relay-policy: the facts have room again for the events the chain holds")
	}
	p.full = full
	return full
}

// isOtherType reports whether err, ParseRequest's, refuses a request of a type other than "new".
func isOtherType(err error) bool {
	refusals, isRefusals := errors.AsType[strict.Errors](err)
	return isRefusals && len(refusals) == 1 && refusals[0].Problem == plugin.UnknownType
}

// source is how the request's event came: its source type, and, for a client's, a keyed hash of its network, the /64
// of an IPv6 address or an IPv4 address, so the plugin keeps no address.
func (p *policyPlugin) source(request plugin.Request) policy.Source {
	source := policy.Source{Type: request.Source}
	if request.Address.IsValid() {
		home, _ := ratelimit.Networks(request.Address)
		source.Network = p.keyer.Key(networkClass, ratelimit.ScopeNetwork64, home.String()).ID
	}
	return source
}

// count counts the chain's decision about one event, and what failed as the plugin recorded what it teaches: the
// rules that failed as they did, and the drafts it couldn't write.
func (p *policyPlugin) count(decision chain.Decision, failedCommits int) {
	switch {
	case decision.Failed:
		p.counts.Add(countErrors, 1)
	case decision.Action == policy.Accept:
		p.counts.Add(countAccepted, 1)
	case decision.Action == policy.Hold:
		p.counts.Add(countHeld, 1)
	default:
		name, counted := p.refused[decision.By]
		if !counted {
			name = countRefusedOther
		}
		p.counts.Add(name, 1)
	}
	p.counts.Add(countErrors, failedCommits)
}
