package main

import (
	"errors"
	"path/filepath"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/policy/rules"
	"github.com/noidme-git/NamusKit/relay/reload"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// builtProfile is what the plugin decides with, as its files give it: its profile's chain, built with every rule
// package's rules, the catalogue in force and the list files the profile names, and whether it answers a request of a
// type other than "new".
type builtProfile struct {
	chain             *chain.Chain
	answersOtherTypes bool
}

// ruleFiles builds the plugin's rules from its files: the profile, the list files beside it, and the catalogue in
// force. It keeps the edition of the catalogue the last build that worked took, so an older copy of the catalogue,
// sent again or restored, never replaces a newer one while the plugin runs: as it starts, the plugin takes the file's
// edition, whatever it is. A reload.File calls its load one build at a time.
type ruleFiles struct {
	// profile and catalogue are the files --profile and --catalogue name; catalogue is "" for none.
	profile, catalogue string
	// drafts is where every build's rules open their ticket drafts, the plugin's tray; nil without --drafts.
	drafts func(contract.TicketDraft)
	// edition is the edition of the catalogue the last build that worked took; 0 before the first.
	edition int
}

// load reads the catalogue in force, if the plugin has one, and the profile, with the list files beside it, through
// files, which watch each, and builds the profile with every rule package's rules, that catalogue and where the
// plugin takes drafts. Its error is a fileFault, naming the flag of the file at fault: a catalogue older than the
// edition in force is refused at its $.version (catalogue.Stale), so the rules built with the newer keep answering.
func (r *ruleFiles) load(files *reload.Files) (*builtProfile, error) {
	inForce, err := r.readCatalogue(files)
	if err != nil {
		return nil, err
	}
	loaded, err := profile.Load(files.Folder(filepath.Dir(r.profile)), filepath.Base(r.profile))
	if err != nil {
		return nil, fileFault{flag: "--profile", err: reload.Describe(err)}
	}
	built, err := profile.Build(loaded, profile.Deps{Rules: rules.Registry(inForce, r.drafts)})
	if err != nil {
		return nil, fileFault{flag: "--profile", err: err}
	}
	if inForce != nil {
		r.edition = inForce.Version()
	}
	return &builtProfile{chain: built, answersOtherTypes: loaded.AnswersOtherTypes()}, nil
}

// readCatalogue reads the catalogue in force through files, at the edition the last build took or a newer one; nil
// when the plugin has none.
func (r *ruleFiles) readCatalogue(files *reload.Files) (*catalogue.Catalogue, error) {
	if r.catalogue == "" {
		return nil, nil
	}
	data, err := files.ReadFile(r.catalogue)
	if err != nil {
		return nil, fileFault{flag: "--catalogue", err: reload.Describe(err)}
	}
	inForce, err := catalogue.Parse(data, r.edition)
	if err != nil {
		return nil, fileFault{flag: "--catalogue", err: err}
	}
	return inForce, nil
}

// fileFault is why the plugin can't use the file a flag names: the error opening or reading it, as reload.Describe
// gives it, or the faults it holds.
type fileFault struct {
	flag string
	err  error
}

// Error is the fault on one line, as a reload's log line gives it: the flag, then the error, a file's faults each at
// its JSON path, separated by semicolons.
func (f fileFault) Error() string {
	return f.flag + ": " + f.err.Error()
}

// lines are the fault as the plugin writes it when it can't start: each fault the file holds on a line of its own,
// at its JSON path, after the flag, or else the fault on one.
func (f fileFault) lines() []string {
	refusals, isRefusals := errors.AsType[strict.Errors](f.err)
	if !isRefusals {
		return []string{f.Error()}
	}
	lines := make([]string, len(refusals))
	for index, refusal := range refusals {
		lines[index] = f.flag + ": " + refusal.Error()
	}
	return lines
}
