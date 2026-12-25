package profile

import (
	"encoding/json"
	"errors"
	"io/fs"
	"slices"
	"strings"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Options are one rule's options, as its profile gives them, and what their references resolve against. Build gives
// a rule's constructor its own; its paths are JSON paths under the options, from "$", the options themselves, as
// strict gives them.
type Options struct {
	raw      json.RawMessage
	at       string // the options' path in the profile, as $.rules[2].options
	scope    config.Scope
	sets     map[string][]string
	fsys     fs.FS
	refusals *strict.Collector
	refused  bool
}

// Decode reads the options into v, a non-nil pointer, strictly, as strict.Decode does, and records each refusal at
// its path. It reports whether nothing was refused. Options the profile leaves out leave v as it is.
func (o *Options) Decode(v any) bool {
	if o.raw == nil {
		return true
	}
	err := strict.Decode(o.raw, v)
	if err == nil {
		return true
	}
	if refusals, isErrors := errors.AsType[strict.Errors](err); isErrors {
		for _, refusal := range refusals {
			o.Refuse(refusal.Path, refusal.Problem)
		}
	} else {
		o.Refuse("$", strict.ValueRefused)
	}
	return false
}

// Refuse records problem at path under the options, such as "$.accept", or "$" for the options themselves. A rule
// made from options with a refusal is never run.
func (o *Options) Refuse(path string, problem strict.Problem) {
	o.refused = true
	o.refusals.Refuse(o.at+strings.TrimPrefix(path, "$"), problem)
}

// Words checks words, at path under the options, as the words of a reason the rule gives: one line a client reads,
// which doesn't end as a rule's brackets do, so they read the same with the rule after them or without. It refuses
// them at path with BadWords when they aren't, empty words included, and reports whether they are. A rule whose
// words a profile may leave out checks them only when it gives them.
func (o *Options) Words(path, words string) bool {
	if (nostr.Reason{Code: nostr.CodeError, Words: words}).Validate() != nil {
		o.Refuse(path, BadWords)
		return false
	}
	return true
}

// Reference is what a reference names: one of the profile's sets, or a list file beside the profile.
type Reference struct {
	// Set is the name of the set it names, and Values are the set's values; both empty for a list file.
	Set    string
	Values []string
	// File is the path of the list file it names, in the profile's file system, and Data is what the file holds;
	// both empty for a set. What a list file holds is for the rule that names it to read.
	File string
	Data []byte
}

// Reference finds what r, at path under the options, names: the profile's set of that name, or else the list file
// at that path beside the profile. It refuses r at path with UnknownReference when it names neither, or a list file
// that can't be read.
func (o *Options) Reference(path string, r config.Ref) (Reference, bool) {
	target := o.scope.Resolve(r)
	switch {
	case target.Set != "":
		return Reference{Set: target.Set, Values: slices.Clone(o.sets[target.Set])}, true
	case target.File != "":
		if data, err := fs.ReadFile(o.fsys, target.File); err == nil {
			return Reference{File: target.File, Data: data}, true
		}
	}
	o.Refuse(path, UnknownReference)
	return Reference{}, false
}

// Secret reports whether the instance names secret, at path under the options, and refuses it at path with
// config.UnknownSecret when it doesn't. It gives no path: package keyfile alone reads a secret's file, so a rule
// keeps the Secret it names, never where its value is.
func (o *Options) Secret(path string, secret config.Secret) bool {
	if _, err := o.scope.SecretPath(secret); err != nil {
		o.Refuse(path, config.UnknownSecret)
		return false
	}
	return true
}
