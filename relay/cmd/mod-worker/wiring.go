package main

import (
	"context"
	"fmt"
	"io"
	"io/fs"
	"net"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/banfile"
	"github.com/noidme-git/NamusKit/relay/casejournal"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/control"
	"github.com/noidme-git/NamusKit/relay/executor"
	"github.com/noidme-git/NamusKit/relay/follow"
	"github.com/noidme-git/NamusKit/relay/holds"
	"github.com/noidme-git/NamusKit/relay/intake"
	"github.com/noidme-git/NamusKit/relay/journal"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/notices"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/rights"
	"github.com/noidme-git/NamusKit/relay/sealed"
	"github.com/noidme-git/NamusKit/relay/spool"
	"github.com/noidme-git/NamusKit/relay/wrap"
)

// parts are what the worker reaches beyond its own files: the relay, as it follows it and publishes to it; the
// relay's store, as the executor changes it; the channel its clocks' alerts go by; the clock; randomness; and where it
// counts and logs. The program makes them from its configuration, and a test makes fakes.
type parts struct {
	link      relaylink.Link
	publisher publisher
	store     executor.Relay
	notifier  notifier // tells the staff of the alerts the clocks raise
	clock     follow.Clock
	random    io.Reader
	tally     tally
	log       func(line string) // takes the lines its modules write, none of which holds an event or a key
}

// opened is the worker as openWorker made it: the worker, its follower of the reports wrapped to the report key,
// the keeper of its cases' clocks, its executor, the data-rights requests it answers, what its desk for the staff's
// orders works on, and the stores it opened, which close closes.
type opened struct {
	worker   *worker
	reports  *follow.Follower
	vanishes *follow.Follower // follows the requests to vanish the relay takes
	clocks   *keeper          // keeps the cases' clocks, and tells the staff
	executor *executor.Executor
	steps    steps // the steps the worker carries out for its executor
	rights   *rights.Rights
	book     *casejournal.Store      // the case journal, which keep signs, and records shredded cases in
	material *sealed.Store           // the sealed store, which keep sweeps
	bans     *banfile.Reader         // the relay's ban list, as it stands
	reasons  []string                // the reasons the operator's catalogue gives, by ID
	orders   *journal.Journal[order] // the record of the staff's orders
	// staff is the staff channel's socket, when the configuration gives one, and closeStaff closes it, once however
	// often it's called: as the worker stops serving it, or as close closes what openWorker opened.
	staff      *net.UnixListener
	closeStaff func() error
	// members are the keys that sign the requests of the members the staff channel serves, each under the member as
	// the stores name them.
	//
	// Bound: fixed, the configuration's members, read as the worker starts.
	members map[string]string
	closers []func() error // the last opened first
}

// close closes what openWorker opened, the last opened first, and returns the first error.
func (o *opened) close() error {
	var first error
	for _, closeOne := range o.closers {
		if err := closeOne(); err != nil && first == nil {
			first = err
		}
	}
	return first
}

// The folders the worker keeps its stores in, inside its moderation module's data folder, and their files.
const (
	casesFolder    = "cases"
	sealedFolder   = "sealed"
	executorFolder = "executor"
	followFolder   = "follow"
	casesFile      = "cases.journal"
	plansFile      = "plans.journal"
	reportsFile    = "reports.resume"
	vanishFile     = "vanish.resume"
)

// openWorker opens the worker s sets up, with keys, on parts: its stores in the moderation module's data folder,
// each made the first time; the keeper of its cases' clocks, on the operator's rota, with the alerts it told before;
// its mailboxes, one for each of its keys' roles; intake, on the operator's catalogue and
// hold rules; the notices, in the profile's words; the spool of drafts; the executor, on the relay's store, its ban
// list, the case journal and, when the configuration gives its control socket, the search relay; the follower of the
// reports wrapped to the report key, which reads the relay's stored events through its scan; the data-rights requests
// it answers; the record of the staff's orders; and, when the configuration gives one, the staff channel's socket. On
// an error it closes what it opened.
func openWorker(s setting, keys workerKeys, p parts) (_ *opened, err error) {
	o := &opened{} // not the result, which each return of an error sets to nil before the close below reads it
	defer func() {
		if err != nil {
			_ = o.close()
		}
	}()
	folders := map[string]string{}
	for _, name := range []string{casesFolder, sealedFolder, executorFolder, followFolder, clocksFolder,
		staffFolder} {
		folders[name] = filepath.Join(s.moderation.Data, name)
		if err := os.MkdirAll(folders[name], 0o700); err != nil {
			return nil, err
		}
	}
	document, err := os.ReadFile(s.profile.Catalogue)
	if err != nil {
		return nil, err
	}
	catalogue, err := intake.ParseCatalogue(document, intake.CatalogueOptions{})
	if err != nil {
		return nil, err
	}
	for _, clock := range catalogue.Clocks {
		if _, given := s.profile.Clocks[clock.ID]; !given {
			return nil, fmt.Errorf("%w: %s", errNoClock, clock.ID)
		}
	}
	for _, reason := range catalogue.Reasons {
		o.reasons = append(o.reasons, reason.ID)
	}
	table, err := rights.Clocks(s.profile.Clocks)
	if err != nil {
		return nil, err
	}
	rota, err := readRota(s.profile.Alerts.Rota)
	if err != nil {
		return nil, err
	}
	book, err := casejournal.Open(casejournal.Options{Dir: folders[casesFolder], Name: casesFile,
		Now: p.clock.Now, Table: table, AuditKey: keys.audit, Random: p.random, Log: p.log})
	if err != nil {
		return nil, err
	}
	o.book = book
	o.closers = slices.Insert(o.closers, 0, book.Close)
	o.clocks, err = openKeeper(keeper{cases: book, table: table, rota: rota, notifier: p.notifier, now: p.clock.Now,
		tally: p.tally}, folders[clocksFolder], p)
	if err != nil {
		return nil, err
	}
	o.closers = slices.Insert(o.closers, 0, o.clocks.told.Close)
	exportLife := time.Duration(s.profile.ExportLife)
	if exportLife == 0 {
		exportLife = rights.DefaultExportLife
	}
	material, err := sealed.Open(sealed.Options{Dir: folders[sealedFolder], Kinds: []sealed.Kind{
		{Name: intake.ReportMaterial, Class: sealed.Online, Retention: s.cases},
		{Name: intake.ReporterMaterial, Class: sealed.Online, Retention: s.cases},
		{Name: rights.ExportMaterial, Class: sealed.Online, Retention: exportLife},
		{Name: rights.RegistrationRecord, Class: sealed.Offline, Retention: s.evidence},
		{Name: eventsMaterial, Class: sealed.Offline, Retention: s.evidence},
	}, MasterKey: keys.master, EvidenceKey: keys.evidence, Now: p.clock.Now, Log: p.log})
	if err != nil {
		return nil, err
	}
	o.material = material
	o.closers = slices.Insert(o.closers, 0, material.Close)
	reportBox := wrap.NewMailbox(keys.report, p.random, p.clock.Now, wrap.Options{})
	operatorBox := wrap.NewMailbox(keys.operator, p.random, p.clock.Now, wrap.Options{})
	stored := p.link.StoredEvents()
	options := intake.Options{Mailbox: reportBox, Catalogue: func() intake.Catalogue { return catalogue },
		Cases: caseStore{journal: book, by: intakeActor}, Material: materialStore{store: material, by: intakeActor},
		Now: p.clock.Now, Limits: intake.DefaultLimits(), Random: p.random}
	if rules := s.profile.Holds; len(rules) > 0 {
		options.HoldRules = func() holds.Rules { return rules }
		options.Records = records{stored: stored, standing: s.standing}
	}
	in, err := intake.New(options)
	if err != nil {
		return nil, err
	}
	words, err := noticesOf(operatorBox, s.profile, catalogue, document)
	if err != nil {
		return nil, err
	}
	drafts, err := spool.Open(s.config.Drafts)
	if err != nil {
		return nil, err
	}
	o.closers = slices.Insert(o.closers, 0, drafts.Close)
	o.steps = steps{cases: book, material: material, notices: words, operator: keys.operator,
		publisher: p.publisher, read: storedReaderOf(p.link, follow.Options{Clock: p.clock, Random: p.random,
			Log: p.log}), stored: stored, tally: p.tally}
	targets := executor.Targets{Relay: p.store, Bans: banfile.NewWriter(s.config.Bans, p.log), Cases: book,
		Runners: o.steps.runners()}
	if s.config.Search != "" {
		targets.Search = control.NewClient(s.config.Search)
	}
	o.executor, err = executor.Open(executor.Options{Dir: folders[executorFolder], Name: plansFile, Targets: targets,
		Now: p.clock.Now, After: p.clock.After, Random: p.random, Log: p.log})
	if err != nil {
		return nil, err
	}
	o.closers = slices.Insert(o.closers, 0, o.executor.Close)
	resume, err := journalOpen(folders[followFolder], reportsFile, p)
	if err != nil {
		return nil, err
	}
	o.closers = slices.Insert(o.closers, 0, resume.Close)
	o.reports, err = p.link.Follower(reportsTo(reportBox.PublicKey()), follow.Options{Resume: resume, Clock: p.clock,
		Random: p.random, Log: p.log})
	if err != nil {
		return nil, err
	}
	vanishResume, err := journalOpen(folders[followFolder], vanishFile, p)
	if err != nil {
		return nil, err
	}
	o.closers = slices.Insert(o.closers, 0, vanishResume.Close)
	o.vanishes, err = p.link.Follower(vanishRequests(), follow.Options{Resume: vanishResume, Clock: p.clock,
		Random: p.random, Log: p.log})
	if err != nil {
		return nil, err
	}
	instance := plans.Instance{Relays: s.profile.Relays, Modules: s.modules,
		Labels: plans.Labels{Namespace: s.profile.Labels.Namespace, Holds: s.profile.Labels.Holds}}
	if o.bans, err = openBans(s.config.Bans, p); err != nil {
		return nil, err
	}
	o.rights, err = rights.New(rights.Options{Instance: instance, Cases: rightsCases{journal: book},
		Executor: o.executor, Material: rightsMaterial{store: material}, Registrations: unrecorded{},
		Labels: relayLabels{stored: stored, operator: operatorBox.PublicKey()}, Bans: o.bans.List,
		Holdings: holdings{journal: book, modules: s.modules}, Mailbox: operatorBox, Now: p.clock.Now,
		ExportLife: exportLife})
	if err != nil {
		return nil, err
	}
	o.orders, err = journal.Open[order](journal.Options{Dir: folders[staffFolder], Name: ordersFile,
		Random: p.random, Log: p.log})
	if err != nil {
		return nil, err
	}
	o.closers = slices.Insert(o.closers, 0, o.orders.Close)
	if c := s.config.Control; c != nil {
		if o.staff, err = control.ListenSocket(c.Socket); err != nil {
			return nil, err
		}
		o.closeStaff = sync.OnceValue(o.staff.Close)
		o.closers = slices.Insert(o.closers, 0, o.closeStaff)
		o.members = c.keys()
	}
	o.worker = &worker{intake: in, notices: words, publisher: p.publisher, cases: book, drafts: drafts,
		instance: instance, stored: stored, executor: o.executor, relay: p.store, clock: p.clock, tally: p.tally}
	return o, nil
}

// openBans opens the reader of the relay's ban list at path, which keeps the list current, making the file empty
// the first time, as the executor appends to it and the relay's other services read it.
func openBans(path string, p parts) (*banfile.Reader, error) {
	file, err := os.OpenFile(path, os.O_RDONLY|os.O_CREATE, 0o600)
	if err != nil {
		return nil, err
	}
	if err := file.Close(); err != nil {
		return nil, err
	}
	return banfile.OpenReader(path, reload.Options{Now: p.clock.Now, Log: p.log})
}

// errNoClock is a catalogue's clock class the profile gives no clock for, so its cases would open with no due time.
const errNoClock problem = "the profile's clocks give none for a class the catalogue names"

// journalOpen opens the follower's resume journal named name in folder.
func journalOpen(folder, name string, p parts) (*journal.Journal[follow.ResumePoint], error) {
	return journal.Open[follow.ResumePoint](journal.Options{Dir: folder, Name: name, Random: p.random, Log: p.log})
}

// noticesOf makes the notices the operator's mailbox writes, in the profile's words: its template files, a folder
// for each language, and each reason's title in each of those languages, as the catalogue's document words it, or in
// the document's first language where it has none in one.
func noticesOf(mailbox *wrap.Mailbox, p profile, catalogue intake.Catalogue, document []byte) (*notices.Notices,
	error) {
	templates := os.DirFS(p.Notices.Templates)
	entries, err := fs.ReadDir(templates, ".")
	if err != nil {
		return nil, err
	}
	titles := notices.Titles{}
	for _, entry := range entries {
		if !entry.IsDir() || strings.HasPrefix(entry.Name(), ".") {
			continue
		}
		words, err := intake.ParseCatalogue(document, intake.CatalogueOptions{Languages: []string{entry.Name()}})
		if err != nil {
			return nil, err
		}
		for _, reason := range words.Reasons {
			if titles[reason.ID] == nil {
				titles[reason.ID] = map[string]string{}
			}
			titles[reason.ID][entry.Name()] = reason.Title
		}
	}
	zone, err := zoneNamed(p.Notices.Zone)
	if err != nil {
		return nil, err
	}
	return notices.New(mailbox, notices.Options{Templates: templates, Fallback: p.Notices.Fallback, Titles: titles,
		AppealWithin: time.Duration(p.Notices.AppealWithin), AppealRoute: p.Notices.AppealRoute, Zone: zone})
}

// records are what the operator's records say beyond a report itself, as intake's hold rules weigh it
// (intake.Records): the relay's stored events, for where a subject is, and the keys the profile gives standing.
type records struct {
	stored   follow.Source
	standing []string
}

// FirstSeen gives the zero time, a key never seen: the relay's write policy keeps no record of when it first saw a
// key that the worker can read, so no rule counts a reporter by their key's age, and a rule that asks for one holds
// nothing until such a record exists. Holding less is the safe side of a rule.
func (records) FirstSeen(ctx context.Context, _ string) (time.Time, error) {
	return time.Time{}, ctx.Err()
}

// HasStanding reports whether the profile gives key's reports standing.
func (r records) HasStanding(ctx context.Context, key string) (bool, error) {
	return slices.Contains(r.standing, key), ctx.Err()
}

// Areas are the geohashes the relay's stored copy of subject tags it with, its g tags: an event's own, or each
// stored version of an address; none for a blob or a key, or a subject the relay doesn't hold.
func (r records) Areas(ctx context.Context, subject cases.Subject) ([]string, error) {
	filter, found := subjectFilter(subject)
	if !found {
		return nil, nil
	}
	events, err := storedEvents(ctx, r.stored, filter)
	if err != nil {
		return nil, err
	}
	var areas []string
	for _, event := range events {
		for _, area := range event.TagValues("g") {
			if !slices.Contains(areas, area) {
				areas = append(areas, area)
			}
		}
	}
	return areas, nil
}

// subjectFilter is the filter of the events subject names that the relay may store, as a step naming it selects them
// (plans.Step.Filters): an event by its ID, and every version of an address; false for a blob or a key, which name
// no one event, and for a value that isn't one of its type.
func subjectFilter(subject cases.Subject) (nostr.Filter, bool) {
	var names plans.Step
	switch subject.Type {
	case cases.SubjectEvent:
		names.Events = []string{subject.Value}
	case cases.SubjectAddress:
		names.Addresses = []string{subject.Value}
	default:
		return nostr.Filter{}, false
	}
	filters, err := names.Filters()
	if err != nil || len(filters) != 1 {
		return nostr.Filter{}, false
	}
	return filters[0], true
}

// errStoredRead is a stored read that gave more events than one subject has.
const errStoredRead failure = "a read of one subject's stored events that gave more than a subject has"

// mostOfASubject is the most stored events one subject's read takes: an event's one, or an address's versions, which
// a relay keeps one of, but for a crowd of versions dated into one second.
const mostOfASubject = 1000

// storedEvents reads the events filter matches that source stores, each once, at most mostOfASubject of them.
func storedEvents(ctx context.Context, source follow.Source, filter nostr.Filter) ([]nostr.Event, error) {
	read, err := source.Events(ctx, filter, false)
	if err != nil {
		return nil, err
	}
	var events []nostr.Event
	for event, err := range read {
		if err != nil {
			return nil, err
		}
		if !filter.Matches(event) || slices.ContainsFunc(events, func(e nostr.Event) bool { return e.ID == event.ID }) {
			continue
		}
		if len(events) == mostOfASubject {
			return nil, errStoredRead
		}
		events = append(events, event)
	}
	return events, nil
}
