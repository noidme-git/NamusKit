package main

import (
	"bufio"
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/counts"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/facts"
	"github.com/noidme-git/NamusKit/relay/policy/plugin"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// maxLine is the longest request line the plugin reads, in bytes: far longer than any event a relay takes, so a
// longer line is no request of the relay's.
const maxLine = 1 << 20

// errTooLong is a line longer than maxLine.
var errTooLong = errors.New("a line longer than the plugin reads")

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
	// type, a rule's failure; and each rule that failed as it recorded what an event teaches.
	countErrors = "errors"
)

// networkClass is the class of the keys the plugin names a network by. Only a key's scope and ID go into its hash,
// so the class names what the key is for, and changes no network's name.
const networkClass ratelimit.Class = "source"

// policyPlugin is the plugin, started: its profile's chain, the facts it decides on, and how it names networks and
// counts what it does.
type policyPlugin struct {
	chain             *chain.Chain
	answersOtherTypes bool
	store             *facts.Store
	keyer             ratelimit.Keyer
	clock             clock
	counts            *counts.Counts
	refused           map[string]string // the counter of each rule's refusals, by the rule's ID
	stopCounts        context.CancelFunc
	countsStopped     chan struct{}
}

// start starts the plugin o describes, logging to log: it reads the catalogue, builds the profile's chain with every
// rule package's rules, opens the ban file and the facts, and starts the counts. Its error names the flag of what it
// couldn't start with, a profile's faults each on a line of its own, at its JSON path.
func start(o options, log func(line string)) (*policyPlugin, error) {
	var now clock = systemClock{}
	if !o.testClock.IsZero() {
		now = newRequestClock(o.testClock)
	}
	floor, versions := 0, listingVersions(nil)
	if o.catalogue != "" {
		data, err := os.ReadFile(o.catalogue)
		if err != nil {
			return nil, fmt.Errorf("--catalogue: %w", describe(err))
		}
		inForce, err := catalogue.Parse(data, 0)
		if err != nil {
			return nil, faults("--catalogue", err)
		}
		floor, versions = inForce.Version(), listingVersions(inForce)
	}
	loaded, err := profile.Load(os.DirFS(filepath.Dir(o.profile)), filepath.Base(o.profile))
	if err != nil {
		return nil, faults("--profile", describe(err))
	}
	rules, err := profile.Build(loaded, profile.Deps{Rules: registry(floor, versions)})
	if err != nil {
		return nil, faults("--profile", err)
	}
	var banList *banfile.Reader
	if o.bans != "" {
		if banList, err = banfile.OpenReader(o.bans, reload.Options{Now: now.Now, Log: log}); err != nil {
			return nil, fmt.Errorf("--bans: %w", describe(err))
		}
	}
	store, err := facts.Open(facts.Options{Dir: o.state, Now: now.Now, Bans: banList, Log: log})
	if err != nil {
		return nil, fmt.Errorf("--state: %w", describe(err))
	}
	keyer, err := ratelimit.NewKeyer(rand.Reader)
	if err != nil {
		store.Close()
		return nil, err
	}
	names, refused := countNames(rules.RuleIDs())
	hourly, err := counts.New("relay-policy", names, now, log)
	if err != nil {
		store.Close()
		return nil, err // the names are the plugin's own, and counts.IsName passed each
	}
	p := &policyPlugin{chain: rules, answersOtherTypes: loaded.AnswersOtherTypes(), store: store, keyer: keyer,
		clock: now, counts: hourly, refused: refused, countsStopped: make(chan struct{})}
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

// faults is err, from what flag names, as the plugin writes it: each fault strict found on a line of its own, at its
// JSON path, after the flag.
func faults(flag string, err error) error {
	refusals, isRefusals := errors.AsType[strict.Errors](err)
	if !isRefusals {
		return fmt.Errorf("%s: %w", flag, err)
	}
	lines := make([]string, len(refusals))
	for index, refusal := range refusals {
		lines[index] = flag + ": " + refusal.Error()
	}
	return errors.New(strings.Join(lines, "\n"))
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

// stop stops the plugin's counts, and closes its facts, returning the error closing them.
func (p *policyPlugin) stop() error {
	p.stopCounts()
	<-p.countsStopped
	return p.store.Close()
}

// serve answers the relay's requests on in, a line each, writing each reply to out, until in ends. It returns an
// error reading in or writing out.
func (p *policyPlugin) serve(in io.Reader, out io.Writer) error {
	lines := bufio.NewReaderSize(in, maxLine+1)
	for {
		line, err := readLine(lines)
		var reply []byte
		switch {
		case errors.Is(err, io.EOF):
			return nil
		case errors.Is(err, errTooLong):
			p.counts.Add(countErrors, 1)
			reply = plugin.Reply("", p.chain.Failure())
		case err != nil:
			return err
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

// readLine reads the next line of lines, with its newline. A line longer than maxLine is read to its end and refused
// with errTooLong; a last line without its newline is a line; io.EOF ends the lines.
func readLine(lines *bufio.Reader) ([]byte, error) {
	line, err := lines.ReadSlice('\n')
	switch {
	case err == nil:
		return line, nil
	case errors.Is(err, bufio.ErrBufferFull):
		for errors.Is(err, bufio.ErrBufferFull) {
			_, err = lines.ReadSlice('\n')
		}
		if err != nil && !errors.Is(err, io.EOF) {
			return nil, err
		}
		return nil, errTooLong
	case errors.Is(err, io.EOF) && len(line) > 0:
		return line, nil
	}
	return nil, err
}

// answer is the reply to the request line gives: the chain's decision about its event, which the chain then records
// in the facts; the chain's failure, for a line that isn't a request the plugin reads; and nil, for no reply, for a
// request of another type when the profile leaves those unanswered.
func (p *policyPlugin) answer(line []byte) []byte {
	request, err := plugin.ParseRequest(line)
	if err != nil {
		p.counts.Add(countErrors, 1)
		if isOtherType(err) && !p.answersOtherTypes {
			return nil
		}
		return plugin.Reply(plugin.EventID(line), p.chain.Failure())
	}
	p.clock.see(request.Received)
	in := policy.Input{Event: request.Event, Raw: request.Raw, Source: p.source(request),
		Received: request.Received, Now: p.clock.Now()}
	decision := p.chain.Decide(in, p.store)
	failed := p.chain.Commit(in, decision, p.store)
	p.count(decision, len(failed))
	return plugin.Reply(request.Event.ID, decision.Verdict)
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

// count counts the chain's decision about one event, and the rules that failed as they recorded what it teaches.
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
