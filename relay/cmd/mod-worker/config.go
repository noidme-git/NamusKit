package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/holds"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
	"github.com/noidme-git/NamusKit/relay/relaylink"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// configVersion is the version of the worker's configuration, and of its moderation profile, this program reads.
const configVersion = 1

// workerConfig is the worker's configuration file: the instance file, which says where the worker keeps its stores,
// where its moderation profile is and which files hold its secrets; and the relay and the files the worker shares with
// the relay's other services. It names no key: the profile names each by its secret.
type workerConfig struct {
	// V is the configuration's version, 1.
	V int `json:"v"`
	// Instance is the instance file's path (package instance), beside the configuration when it's relative. Its
	// moderation module gives the folder the worker keeps its stores in, its profile, and how long its cases' material
	// and its evidence are kept.
	Instance string `json:"instance"`
	// Relay is the relay the worker follows and publishes to (package relaylink). Read over its socket, the stored
	// gift wraps of a crowded second would stop at the relay's cap on a read, and a report wrapped past it would go
	// unanswered, and stay on the relay until its wrap is pruned: so a relay with a scan is read through it.
	Relay relaylink.Config `json:"relay"`
	// Store is the command the executor changes the relay's store with, as package executor's Strfry runs it: the
	// binary's absolute path, then the arguments it takes before its own, such as the relay's configuration.
	Store []string `json:"store"`
	// Drafts is the folder of the drafts the relay's services write for the worker (package spool).
	Drafts string `json:"drafts"`
	// Bans is the relay's ban list file, which the executor appends to and the relay's services read.
	Bans string `json:"bans"`
	// Search is the absolute path of the search relay's control socket (package control), which the executor evicts
	// from search what a plan removes on, given when the instance runs the search relay. Without it, the executor
	// refuses whole each plan that evicts on such an instance (executor.ErrNoTarget).
	Search string `json:"search"`
	// Export serves the data-rights exports people ask for (SR12), when it's given.
	Export *exportConfig `json:"export"`
	// Control serves the staff channel, when it's given: the socket the sessions of the operator's staff come to.
	Control *controlConfig `json:"control"`
}

// profile is the worker's moderation profile, the moderation module's in the instance file: the operator's words and
// rules, as the operator sets them. Paths in it are beside it when they're relative.
type profile struct {
	// V is the profile's version, 1.
	V int `json:"v"`
	// Keys names the files of the worker's keys, each by its secret.
	Keys keyNames `json:"keys"`
	// Catalogue is the path of the operator's report catalogue: the document the operator signs and publishes for
	// people's devices, as intake.ParseCatalogue reads it.
	Catalogue string `json:"catalogue"`
	// Clocks are the clocks the cases open on, by their class, which the catalogue's reasons name.
	//
	// Bound: fixed, the profile's, read as the worker starts.
	Clocks cases.Table `json:"clocks"`
	// Holds are the operator's automatic hold rules (package holds); none holds nothing.
	Holds holds.Rules `json:"holds"`
	// Standing is the path of the list of keys whose reports the operator gives standing, beside the profile when
	// it's relative: one of them holds what it's about, however many reporters a hold rule asks for. A profile holds
	// no key (config.RefuseInlineKeys), so the list is a file of its own, written as the relay's other key lists are:
	// one key a line, as 64 lowercase hex digits, a blank line and a line starting with "#" holding none. None gives
	// no key standing.
	Standing string `json:"standing"`
	// Labels is how the operator labels its moderators' decisions in public; none publishes no label.
	Labels labelsConfig `json:"labels"`
	// Notices are how the operator's notices are written (package notices).
	Notices noticesConfig `json:"notices"`
	// Relays are the links the instance's relay answers at, ws or wss URLs, as a request to vanish names the relays
	// it's meant for.
	Relays []string `json:"relays"`
	// ExportLife is how long a data-rights export's link works; zero for package rights' default, 7 days.
	ExportLife config.Duration `json:"exportLife"`
	// Alerts are how the staff are told that a case's clock has come to a point: who by the rota, and where.
	Alerts alertsConfig `json:"alerts"`
}

// labelsConfig is how the operator labels its moderators' decisions in public (plans.Labels).
type labelsConfig struct {
	// Namespace is the operator's label namespace, NIP-32's L; empty for none.
	Namespace string `json:"namespace"`
	// Holds labels a held subject held while it's held.
	Holds bool `json:"holds"`
}

// noticesConfig is how the operator's notices are written (notices.Options).
type noticesConfig struct {
	// Templates is the folder of the notices' template files, a folder for each language.
	Templates string `json:"templates"`
	// Fallback are the languages a notice is written in when its subject's language finds none of the templates'.
	Fallback []string `json:"fallback"`
	// AppealWithin is how long after a decision it may be appealed; zero offers no appeal.
	AppealWithin config.Duration `json:"appealWithin"`
	// AppealRoute is where an appeal goes, outside the operator: an https URL; given with AppealWithin.
	AppealRoute string `json:"appealRoute"`
	// Zone is the time zone a notice's times are written in, by its IANA name, such as "Asia/Kolkata"; empty for UTC.
	Zone string `json:"zone"`
}

// What a configuration or a profile is refused with, beside its values' own refusals.
const (
	unknownVersion strict.Problem = "a version this worker doesn't read"
	noPath         strict.Problem = "no path: the configuration names each file the worker reads or shares"
	notAbsolute    strict.Problem = "not an absolute path: the command's binary is never looked for on a PATH"
	searchRelative strict.Problem = "not an absolute path: the search relay's control socket, as the relay is given it"
	noModeration   strict.Problem = "no moderation module: the instance runs the worker as its moderation module"
	noRetention    strict.Problem = "no retention: the moderation module says how long cases and evidence are kept"
	noZone         strict.Problem = "not a time zone: an IANA zone's name, such as Asia/Kolkata"
	noWebhook      strict.Problem = "no webhook: name the secret whose file holds the URL the clocks' alerts go to"
)

// readConfig reads the worker's configuration file at path, and refuses one that breaks its rules, saying where. The
// instance file's path comes back as a path the worker opens: beside the configuration when it's relative.
func readConfig(path string) (workerConfig, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return workerConfig{}, err
	}
	var c workerConfig
	if err := strict.DecodeFile(data, &c, config.RefuseInlineKeys()); err != nil {
		return workerConfig{}, err
	}
	var refusals strict.Collector
	if c.V != configVersion {
		refusals.Refuse("$.v", unknownVersion)
	}
	for _, file := range []struct{ field, path string }{{"instance", c.Instance}, {"drafts", c.Drafts},
		{"bans", c.Bans}} {
		if file.path == "" {
			refusals.Refuse("$."+file.field, noPath)
		}
	}
	switch {
	case len(c.Store) == 0:
		refusals.Refuse("$.store", noPath)
	case !filepath.IsAbs(c.Store[0]):
		refusals.Refuse("$.store[0]", notAbsolute)
	}
	if c.Search != "" && !filepath.IsAbs(c.Search) {
		refusals.Refuse("$.search", searchRelative)
	}
	c.Relay.Check("$.relay", &refusals)
	if c.Export != nil {
		c.Export.check("$.export", &refusals)
	}
	if c.Control != nil {
		c.Control.check("$.control", &refusals)
	}
	if err := refusals.Err(); err != nil {
		return workerConfig{}, err
	}
	c.Instance = beside(path, c.Instance)
	return c, nil
}

// setting is what the worker is set up with, read from its configuration, its instance file and its profile.
type setting struct {
	config     workerConfig
	moderation instance.Module // the instance's moderation module
	scope      config.Scope    // what the profile's secrets resolve against
	profile    profile
	profileAt  string         // the profile's path
	cases      time.Duration  // how long a case's material is kept, sealed
	evidence   time.Duration  // how long evidence is kept under the offline key
	modules    []plans.Module // the modules the instance runs beside its relay and the worker, as plans name them
	standing   []string       // the keys the profile's standing list gives standing
}

// readSetting reads the worker's configuration at path, the instance file it names, and the moderation profile the
// instance's moderation module names, beside the instance file. It refuses an instance with no moderation module, or
// one that gives no retention for cases or evidence, and a profile that breaks its rules.
func readSetting(path string) (setting, error) {
	c, err := readConfig(path)
	if err != nil {
		return setting{}, fmt.Errorf("%s: %w", path, err)
	}
	data, err := os.ReadFile(c.Instance)
	if err != nil {
		return setting{}, err
	}
	read, err := instance.Parse(data)
	if err != nil {
		return setting{}, fmt.Errorf("%s: %w", c.Instance, err)
	}
	s := setting{config: c}
	found := false
	for _, module := range read.Modules {
		switch module.Module {
		case instance.Moderation:
			s.moderation, found = module, true
		case instance.Policy:
			s.modules = append(s.modules, plans.ModulePolicy)
		case instance.Search:
			s.modules = append(s.modules, plans.ModuleSearch)
		case instance.Blob:
			s.modules = append(s.modules, plans.ModuleBlob)
		case instance.Push:
			s.modules = append(s.modules, plans.ModulePush)
		}
	}
	if !found {
		return setting{}, fmt.Errorf("%s: %w", c.Instance, strict.Errors{{Path: "$.modules", Problem: noModeration}})
	}
	retention := s.moderation.Retention
	if retention.Cases == nil || retention.Evidence == nil {
		return setting{}, fmt.Errorf("%s: %w", c.Instance, strict.Errors{{Path: "$.modules", Problem: noRetention}})
	}
	s.cases, s.evidence = time.Duration(*retention.Cases), time.Duration(*retention.Evidence)
	s.profileAt = filepath.Join(filepath.Dir(c.Instance), s.moderation.Profile)
	s.scope = read.Scope(s.profileAt, nil)
	if s.profile, err = readProfile(s.profileAt); err != nil {
		return setting{}, fmt.Errorf("%s: %w", s.profileAt, err)
	}
	if s.standing, err = readStanding(s.profile.Standing); err != nil {
		return setting{}, fmt.Errorf("%s: %w", s.profile.Standing, err)
	}
	return s, nil
}

// errNotAKey is a line of the standing list that is neither a key, as 64 lowercase hex digits, nor blank, nor a
// comment.
const errNotAKey problem = "a line that isn't a key: 64 lowercase hex digits, a blank line or a comment"

// readStanding reads the keys the standing list at path names, each once, as Profile.Standing says the list is
// written; none for no list. It refuses a line that isn't a key by its number, never its text.
func readStanding(path string) ([]string, error) {
	if path == "" {
		return nil, nil
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var keys []string
	number := 0
	for line := range strings.Lines(string(data)) {
		number++
		switch key := strings.TrimSpace(line); {
		case key == "" || strings.HasPrefix(key, "#"):
		case !nostr.IsPublicKey(key):
			return nil, fmt.Errorf("line %d: %w", number, errNotAKey)
		case !slices.Contains(keys, key):
			keys = append(keys, key)
		}
	}
	return keys, nil
}

// readProfile reads the moderation profile at path, and refuses one that breaks its rules, saying where. Its paths
// come back as paths the worker opens: beside the profile when they're relative.
func readProfile(path string) (profile, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return profile{}, err
	}
	var p profile
	if err := strict.DecodeFile(data, &p, config.RefuseInlineKeys()); err != nil {
		return profile{}, err
	}
	var refusals strict.Collector
	if p.V != configVersion {
		refusals.Refuse("$.v", unknownVersion)
	}
	if p.Catalogue == "" {
		refusals.Refuse("$.catalogue", noPath)
	}
	if p.Notices.Templates == "" {
		refusals.Refuse("$.notices.templates", noPath)
	}
	if p.Alerts.Rota == "" {
		refusals.Refuse("$.alerts.rota", noPath)
	}
	if p.Alerts.Webhook.URL == (config.Secret{}) {
		refusals.Refuse("$.alerts.webhook.url", noWebhook)
	}
	if _, err := zoneNamed(p.Notices.Zone); err != nil {
		refusals.Refuse("$.notices.zone", noZone)
	}
	if err := refusals.Err(); err != nil {
		return profile{}, err
	}
	p.Catalogue = beside(path, p.Catalogue)
	p.Notices.Templates = beside(path, p.Notices.Templates)
	p.Alerts.Rota = beside(path, p.Alerts.Rota)
	if p.Standing != "" {
		p.Standing = beside(path, p.Standing)
	}
	return p, nil
}

// zoneNamed is the time zone of the IANA name, or UTC for none.
func zoneNamed(name string) (*time.Location, error) {
	if name == "" {
		return time.UTC, nil
	}
	zone, err := time.LoadLocation(name)
	if err != nil || name == "Local" {
		return nil, errors.Join(errors.New("not a time zone"), err)
	}
	return zone, nil
}

// beside is path as the file at from names it: beside that file when it's relative.
func beside(from, path string) string {
	if filepath.IsAbs(path) {
		return path
	}
	return filepath.Join(filepath.Dir(from), path)
}
