package main

import (
	"errors"
	"path/filepath"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/policy/chain"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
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

// loadProfile reads the catalogue o names, if any, and the profile, with the list files beside it, through files,
// which watch each, and builds the profile. Its error is a fileFault, naming the flag of the file at fault.
func (o options) loadProfile(files *reload.Files) (*builtProfile, error) {
	floor, versions := 0, listingVersions(nil)
	if o.catalogue != "" {
		data, err := files.ReadFile(o.catalogue)
		if err != nil {
			return nil, fileFault{flag: "--catalogue", err: describe(err)}
		}
		inForce, err := catalogue.Parse(data, 0)
		if err != nil {
			return nil, fileFault{flag: "--catalogue", err: err}
		}
		floor, versions = inForce.Version(), listingVersions(inForce)
	}
	loaded, err := profile.Load(files.Folder(filepath.Dir(o.profile)), filepath.Base(o.profile))
	if err != nil {
		return nil, fileFault{flag: "--profile", err: describe(err)}
	}
	built, err := profile.Build(loaded, profile.Deps{Rules: registry(floor, versions)})
	if err != nil {
		return nil, fileFault{flag: "--profile", err: err}
	}
	return &builtProfile{chain: built, answersOtherTypes: loaded.AnswersOtherTypes()}, nil
}

// fileFault is why the plugin can't use the file a flag names: the error opening or reading it, as describe gives it,
// or the faults it holds.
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
