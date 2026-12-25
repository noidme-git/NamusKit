package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/blobauth/quota"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/blobstore"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/counts"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/spool"
)

// site is one namespace as the server runs it: its rules, and the parts that keep its blobs and decide on them.
//
// Bound: fixed, the words of the namespace's profile and the server's.
type site struct {
	origins []string // "https://" and each of its hosts: its blobs' URLs, the first its descriptors'
	rules   blob.Rules
	words   refusalWords // its refusals' words by their rule's id: its profile's, and the server's for the rest
	reports *reportPace  // paces the reports each network sends, where it takes reports; nil where it takes none
	store   blobstore.Store
	index   *blobstore.Index
	life    *bloblife.Lifecycle
	auth    *blobauth.Auth
	quota   *quota.Quota
	sweeper *blobstore.Sweeper
	drafts  *spool.Spool
	counts  *counts.Counts
	safety  *safety
	authors *knownAuthors // the keys its relay knows, where the site follows them itself; nil where it doesn't
	// ruleChecks are the checks of uploads against their rules that the server's namespaces share (siteParts).
	ruleChecks chan struct{}
}

// siteParts are what a site runs on beyond its profile: main opens them from the configuration, and a test gives
// fakes.
type siteParts struct {
	// name is the namespace's name, which its counts' lines give.
	name string
	// hosts are the namespace's hosts, the first the one its descriptors name.
	hosts []string
	// store keeps the namespace's bytes, and index their records.
	store blobstore.Store
	index *blobstore.Index
	// drafts is the spool the moderation worker reads ticket drafts from.
	drafts *spool.Spool
	// classifier checks each new blob; nil for a namespace that checks none.
	classifier contract.Classifier
	// purger drops a cache's copies of a blob no longer served; nil for no cache in front of the server.
	purger contract.CachePurger
	// known says which keys the namespace's relay knows, for a profile whose uploaders are relayKnown; nil for the
	// authors of the events source gives, which the site follows while it runs (knownAuthors).
	known contract.KnownKeys
	// source is the relay whose events name the namespace's blobs, and whose authors are its known keys by default,
	// read over its socket for the events that arrive; nil where no event names them.
	source follow.Source
	// ruleChecks are the checks of uploads against their rules that the server's namespaces share: a token for each
	// that may run at once (newRuleChecks).
	ruleChecks chan struct{}
	// stored is where the namespace reads the relay's stored events, its sweeps and its known keys' follower alike:
	// the relay's own scan of its database, which a configuration gives by default, as a scan gives a second's events
	// whole, however many an author dates into it, where a read over the socket gives them only as far as the relay's
	// cap on a read. Nil reads them from source: for a relay with no scan, and tests.
	stored follow.Source
	// bans gives the relay's ban list as it is now.
	bans func() *bans.List
	// clock is the time every part reads and waits on.
	clock follow.Clock
	// random keys the quota's hashes of keys and addresses.
	random io.Reader
	// log takes the counts' lines and the sweeps'.
	log func(line string)
}

// storedEvents is where the namespace reads its relay's stored events: stored, or source for a relay with no scan;
// nil where it has no relay. A sweep reads no event that arrives, so this is the one source its sweeper reads.
func (p siteParts) storedEvents() follow.Source {
	if p.stored != nil {
		return p.stored
	}
	return p.source
}

// countNames are the counters each site's hourly line gives: what it served, kept and refused, by its fixed names,
// so no key, address, hash or URL reaches the log.
func countNames() []string {
	return []string{"served", "uploaded", "uploaded.again", "preflights", "deleted", "listed", "reported",
		"refused.invalid", "refused.auth-required", "refused.blocked", "refused.restricted", "refused.rate-limited",
		"refused.error", "checks.clean", "checks.flagged", "checks.blocked", "checks.undecided", "checks.failed",
		"failures", "takedowns", "quarantines", "purges.failed"}
}

// newSite makes the site a namespace runs as, from its profile and its parts, or refuses a profile its parts refuse,
// and parts with no room to check an upload against its rules.
func newSite(p profile, parts siteParts) (*site, error) {
	if err := p.Rules.Validate(); err != nil {
		return nil, fmt.Errorf("rules: %w", err)
	}
	if cap(parts.ruleChecks) == 0 {
		return nil, errors.New("no ruleChecks: a site checks uploads against its rules in the server's (newRuleChecks)")
	}
	origins := make([]string, 0, len(parts.hosts))
	for _, host := range parts.hosts {
		origins = append(origins, "https://"+host)
	}
	life, err := bloblife.New(bloblife.Options{Policy: p.policy(), Classifier: parts.classifier, Bans: parts.bans,
		Now: parts.clock.Now})
	if err != nil {
		return nil, err
	}
	known, authors := parts.known, (*knownAuthors)(nil)
	if p.Uploaders == uploadersRelayKnown && known == nil && parts.source != nil {
		authors, err = newKnownAuthors(parts.source, p.Known, follow.Options{Stored: parts.stored,
			Clock: parts.clock, Log: func(line string) { parts.log("known keys: " + line) }})
		if err != nil {
			return nil, err
		}
		known = authors
	}
	authConfig, err := p.authConfig(parts.hosts, known)
	if err != nil {
		return nil, err
	}
	auth, err := blobauth.New(authConfig, parts.clock.Now)
	if err != nil {
		return nil, err
	}
	keyer, err := ratelimit.NewKeyer(parts.random)
	if err != nil {
		return nil, err
	}
	stored := func() quota.Stored { return quota.Stored{Bytes: parts.index.Bytes(), Blobs: parts.index.Blobs()} }
	allowance, err := quota.New(p.quotaConfig(), keyer, stored, parts.clock.Now)
	if err != nil {
		return nil, err
	}
	var reports *reportPace
	if p.Reports {
		if reports, err = newReportPace(p.ReportPace, keyer, parts.clock.Now); err != nil {
			return nil, err
		}
	}
	sweeper, err := blobstore.NewSweeper(blobstore.SweeperOptions{Index: parts.index, Lifecycle: life,
		Purger: parts.purger, Origins: origins, Source: parts.storedEvents(),
		Filter: nostr.Filter{Kinds: p.Sweep.Kinds}, Every: time.Duration(p.Sweep.Every), Clock: parts.clock,
		Log: parts.log})
	if err != nil {
		return nil, err
	}
	lines, err := counts.New("blob-server."+parts.name, countNames(), parts.clock, parts.log)
	if err != nil {
		return nil, err
	}
	s := &site{origins: origins, rules: p.Rules, words: serverWords().with(p.Words), reports: reports,
		store: parts.store, index: parts.index, life: life, auth: auth, quota: allowance, sweeper: sweeper,
		drafts: parts.drafts, counts: lines, authors: authors, ruleChecks: parts.ruleChecks}
	s.safety = newSafety(s, parts.classifier != nil, parts.clock)
	return s, nil
}

// run keeps the site's clocks going until ctx ends: its hourly counts, its sweeps, its follower of the keys its relay
// knows, where it has one, and its blobs' safety checks, those pending as it starts among them.
func (s *site) run(ctx context.Context) {
	s.safety.start(ctx)
	go s.counts.Run(ctx)
	var following sync.WaitGroup
	if s.authors != nil {
		following.Go(func() { _ = s.authors.run(ctx) })
	}
	_ = s.sweeper.Run(ctx)
	following.Wait()
	s.safety.wait()
}

// refuse answers with the refusal, and counts it by its code.
func (s *site) refuse(w http.ResponseWriter, r refusal) {
	s.counts.Add("refused."+string(r.reason.Code), 1)
	refuse(w, r)
}

// purge drops the copies a cache keeps of the blobs the namespace no longer serves, as the index owes them. One that
// fails stays owed, for the next sweep.
func (s *site) purge(ctx context.Context) {
	if err := s.sweeper.Purge(ctx); err != nil {
		s.counts.Add("purges.failed", 1)
	}
}
