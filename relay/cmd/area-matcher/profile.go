package main

import (
	"bytes"
	"errors"
	"fmt"
	"net/netip"
	"net/url"
	"os"
	"path"
	"slices"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/keyfile"
	"github.com/noidme-git/NamusKit/relay/push"
	"github.com/noidme-git/NamusKit/relay/pushenv"
	"github.com/noidme-git/NamusKit/relay/strict"
	"github.com/noidme-git/NamusKit/relay/watch"
)

// profileVersion is the version of the profile format the matcher reads, its "v".
const profileVersion = 1

// defaultCredentialAge is how long before the matcher's time a credential may be dated when the profile doesn't say:
// the 60 seconds NIP-98 suggests.
const defaultCredentialAge = time.Minute

// What a profile is refused with, beside its values' own refusals and unknownVersion.
const (
	badPushURL strict.Problem = "not the push relay's URL: https, or http to a loopback address written as one, " +
		"with a host and no user or fragment"
	noKeyID          strict.Problem = "no keyID: the ID of the push relay's key, from 0 to 255"
	noTemplates      strict.Problem = `no templates: "@" and the push template set's file beside the profile`
	unknownTemplate  strict.Problem = "a template the set doesn't give"
	templateValues   strict.Problem = "a template whose values aren't one id and one count"
	templateThread   strict.Problem = "a template that asks for a thread ID, which an alert doesn't give"
	templateCollapse strict.Problem = "a template whose collapse prefix leaves no room for an alert ID"
	badServerKey     strict.Problem = "a key no request seals to"
	emptyLabel       strict.Problem = "an empty label"
)

// profile is the matcher's profile as it loaded: where its alerts go, and what it takes from a device. The matcher
// reads it again when its file changes or on SIGHUP, so each request and each alert takes the profile as it is then.
type profile struct {
	// push is the push relay the alerts go to, and the template they're made from.
	push pushTarget
	// limits are what one watch may hold, which each body is read with.
	limits watch.Limits
	// window is how far from the matcher's time a request's credential may be dated: its After is the limits' Skew.
	window httpauth.Window
}

// pushTarget is the push relay the alerts go to: its URL, its key and labels, and the template an alert names.
type pushTarget struct {
	url      string
	key      pushenv.ServerKey
	labels   pushenv.Labels
	template alertTemplate
}

// alertTemplate is the push template an alert names, with the keys its two values go under, the watch's alert ID and
// the count of the new listings, and its collapse rule, which says whether an alert asks for a collapse ID.
type alertTemplate struct {
	name     string
	idKey    string
	countKey string
	collapse push.IDRule
}

// profileFile is a profile as its file gives it. Each secret is named by its path in the instance's secrets
// ("#secret:name"), never written in the file.
type profileFile struct {
	// V is the format's version: profileVersion.
	V int `json:"v"`
	// Push is where the alerts go.
	Push pushFile `json:"push"`
	// Limits are what one watch may hold, and how a request's credential is dated; each one left out keeps its default.
	Limits limitsFile `json:"limits"`
}

// pushFile is the push relay a profile names.
type pushFile struct {
	// URL is where the alerts are posted: https, or http to a loopback address written as one.
	URL string `json:"url"`
	// KeyID is the ID of the push relay's key, which each request names.
	KeyID *uint8 `json:"keyID"`
	// Key is the secret whose file holds the push relay's X25519 public key, as 64 hex digits and a newline or none.
	Key config.Secret `json:"key"`
	// Labels are the secrets whose files hold the labels the push relay's envelope is bound to.
	Labels labelsFile `json:"labels"`
	// Templates is the push template set's file beside the profile, a copy of the push relay's own.
	Templates config.Ref `json:"templates"`
	// Template names the set's template an alert is made from: one whose values are one id, the watch's, and one
	// count, the new listings'.
	Template string `json:"template"`
}

// labelsFile names the secrets that hold the push relay's labels: each file holds one label's bytes, and a newline
// after them or none.
type labelsFile struct {
	// Request is the secret that holds the requests' label.
	Request config.Secret `json:"request"`
	// Answer is the secret that holds the answers' label.
	Answer config.Secret `json:"answer"`
}

// limitsFile is the limits a profile gives: watch.Limits, and the age a credential may have.
type limitsFile struct {
	Lengths        [2]int          `json:"lengths"`
	MaxValues      int             `json:"maxValues"`
	MaxWordBytes   int             `json:"maxWordBytes"`
	MaxPassBytes   int             `json:"maxPassBytes"`
	MaxLifetime    config.Duration `json:"maxLifetime"`
	Skew           config.Duration `json:"skew"`
	CredentialAge  config.Duration `json:"credentialAge"`
	MaxCounted     int             `json:"maxCounted"`
	MinQuietPeriod config.Duration `json:"minQuietPeriod"`
}

// defaultLimitsFile is the limits a profile keeps for those it leaves out: watch's defaults, and NIP-98's age.
func defaultLimitsFile() limitsFile {
	d := watch.DefaultLimits()
	return limitsFile{Lengths: d.Lengths, MaxValues: d.MaxValues, MaxWordBytes: d.MaxWordBytes,
		MaxPassBytes: d.MaxPassBytes, MaxLifetime: config.Duration(d.MaxLifetime), Skew: config.Duration(d.Skew),
		CredentialAge: config.Duration(defaultCredentialAge), MaxCounted: d.MaxCounted,
		MinQuietPeriod: config.Duration(d.MinQuietPeriod)}
}

// watchLimits are the limits as package watch takes them.
func (l limitsFile) watchLimits() watch.Limits {
	return watch.Limits{Lengths: l.Lengths, MaxValues: l.MaxValues, MaxWordBytes: l.MaxWordBytes,
		MaxPassBytes: l.MaxPassBytes, MaxLifetime: time.Duration(l.MaxLifetime), Skew: time.Duration(l.Skew),
		MaxCounted: l.MaxCounted, MinQuietPeriod: time.Duration(l.MinQuietPeriod)}
}

// loadProfile is the loader of the profile scope names, for package reload: it reads a profile's data strictly,
// refusing a value shaped like a key wherever it stands, then reads what it names through scope: the secrets' files,
// with package keyfile, and the push template set beside it. A refusal names where in the profile, and never holds a
// value from it or from a secret's file.
func loadProfile(scope config.Scope) func(data []byte) (profile, error) {
	return func(data []byte) (profile, error) {
		read := profileFile{Limits: defaultLimitsFile()}
		if err := strict.DecodeFile(data, &read, config.RefuseInlineKeys()); err != nil {
			return profile{}, err
		}
		var refusals strict.Collector
		read.check(scope, &refusals)
		if err := refusals.Err(); err != nil {
			return profile{}, err
		}
		limits := read.Limits.watchLimits()
		if err := limits.Check(); err != nil {
			return profile{}, fmt.Errorf("$.limits: %w", err)
		}
		target, err := read.Push.load(scope)
		if err != nil {
			return profile{}, err
		}
		return profile{push: target, limits: limits,
			window: httpauth.Window{Before: time.Duration(read.Limits.CredentialAge), After: limits.Skew}}, nil
	}
}

// check refuses, into refusals, a profile of another version, and the values a profile must give or can't give,
// before any file it names is read.
func (p profileFile) check(scope config.Scope, refusals *strict.Collector) {
	if p.V != profileVersion {
		refusals.Refuse("$.v", unknownVersion)
	}
	if !isPushURL(p.Push.URL) {
		refusals.Refuse("$.push.url", badPushURL)
	}
	if p.Push.KeyID == nil {
		refusals.Refuse("$.push.keyID", noKeyID)
	}
	for _, named := range []struct {
		path   string
		secret config.Secret
	}{{"$.push.key", p.Push.Key}, {"$.push.labels.request", p.Push.Labels.Request},
		{"$.push.labels.answer", p.Push.Labels.Answer}} {
		if _, err := scope.SecretPath(named.secret); err != nil {
			refusals.Refuse(named.path, config.UnknownSecret)
		}
	}
	if scope.Resolve(p.Push.Templates).File == "" {
		refusals.Refuse("$.push.templates", noTemplates)
	}
	if p.Limits.CredentialAge <= 0 {
		refusals.Refuse("$.limits.credentialAge", notAboveZero)
	}
}

// load reads the push relay's key and labels from their secrets' files, and the alert's template from the set beside
// the profile, and checks that a request seals to the key under the labels. The checks before it passed.
func (p pushFile) load(scope config.Scope) (pushTarget, error) {
	keyFile, err := keyfile.Load(scope, p.Key)
	if err != nil {
		return pushTarget{}, fmt.Errorf("$.push.key: %w", err)
	}
	key, err := keyFile.HexBytes(len(pushenv.ServerKey{}.Key))
	if err != nil {
		return pushTarget{}, fmt.Errorf("$.push.key: %w", err)
	}
	target := pushTarget{url: p.URL, key: pushenv.ServerKey{ID: *p.KeyID, Key: [32]byte(key)}}
	clear(key)
	var refusals strict.Collector
	if target.labels.Request, err = readLabel(scope, p.Labels.Request, "$.push.labels.request", &refusals); err != nil {
		return pushTarget{}, err
	}
	if target.labels.Answer, err = readLabel(scope, p.Labels.Answer, "$.push.labels.answer", &refusals); err != nil {
		return pushTarget{}, err
	}
	if target.template, err = readTemplate(scope, p.Templates, p.Template, &refusals); err != nil {
		return pushTarget{}, err
	}
	if err := refusals.Err(); err != nil {
		return pushTarget{}, err
	}
	if !seals(target.key, target.labels) {
		return pushTarget{}, strict.Errors{{Path: "$.push.key", Problem: badServerKey}}
	}
	return target, nil
}

// readLabel reads the label secret names, at the profile's path at: its file's bytes, a newline after them dropped. It
// refuses an empty label into refusals, and returns the error of a file keyfile refuses, after at.
func readLabel(scope config.Scope, secret config.Secret, at string, refusals *strict.Collector) ([]byte, error) {
	held, err := keyfile.Load(scope, secret)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", at, err)
	}
	label := bytes.TrimSuffix(held.Bytes(), []byte("\n"))
	if len(label) == 0 {
		refusals.Refuse(at, emptyLabel)
	}
	return label, nil
}

// readTemplate reads the template set ref names beside the profile, and finds the template named name in it, with
// the keys of its values and its collapse rule. It refuses into refusals a name the set doesn't give, and a template
// an alert can't fill (alertTemplateOf); and returns the error of a set that can't be read or that package push
// refuses, which names the set's file.
func readTemplate(scope config.Scope, ref config.Ref, name string, refusals *strict.Collector) (alertTemplate,
	error) {
	file := scope.Resolve(ref).File
	data, err := os.ReadFile(file)
	if err != nil {
		return alertTemplate{}, fmt.Errorf("$.push.templates: %w", err)
	}
	set, err := push.ParseTemplateSet(data)
	if err != nil {
		return alertTemplate{}, fmt.Errorf("$.push.templates: %s: %w", path.Base(file), err)
	}
	found, problem := alertTemplateOf(set, name)
	if problem != "" {
		refusals.Refuse("$.push.template", problem)
	}
	return found, nil
}

// alertTemplateOf finds the template named name in set, with the keys of its one id value and its one count value,
// and its collapse rule. It gives unknownTemplate for a name the set doesn't give, templateValues for a template with
// other values, templateThread for one that asks for a thread ID, and templateCollapse for one whose collapse prefix
// leaves no room for an alert ID within an ID's length: an alert gives the values, and asks for the prefix and the
// watch's alert ID as its collapse ID when the template takes one, so a newer alert of the watch replaces the older.
func alertTemplateOf(set push.TemplateSet, name string) (alertTemplate, strict.Problem) {
	index := slices.IndexFunc(set.Templates, func(t push.Template) bool { return t.Name == name })
	if index < 0 {
		return alertTemplate{}, unknownTemplate
	}
	template := set.Templates[index]
	found := alertTemplate{name: name, collapse: template.Collapse}
	for _, value := range template.Values {
		switch {
		case value.Kind == push.ValueID && found.idKey == "":
			found.idKey = value.Key
		case value.Kind == push.ValueCount && found.countKey == "":
			found.countKey = value.Key
		default:
			return alertTemplate{}, templateValues
		}
	}
	switch {
	case found.idKey == "" || found.countKey == "":
		return alertTemplate{}, templateValues
	case template.Thread.Rule == push.RuleAsked:
		return alertTemplate{}, templateThread
	case found.collapse.Rule == push.RuleAsked && !found.collapse.Takes(found.collapse.Prefix+watch.AlertID("")):
		return alertTemplate{}, templateCollapse
	}
	return found, ""
}

// seals reports whether a request seals to key under labels: package pushenv refuses a key no request seals to, such
// as a point of low order, only as it seals one.
func seals(key pushenv.ServerKey, labels pushenv.Labels) bool {
	envelope, err := pushenv.New(labels)
	if err != nil {
		return false
	}
	_, err = envelope.Seal([]byte("{}"), pushenv.RequestID{}, key)
	return !errors.Is(err, pushenv.ErrServerKey)
}

// isPushURL reports whether text is a URL the alerts may be posted to: https, or http only to a loopback address
// written as one, so a request crosses no network in clear; with a host, and no user or fragment.
func isPushURL(text string) bool {
	parsed, err := url.Parse(text)
	if err != nil || parsed.User != nil || parsed.Opaque != "" || parsed.Host == "" || strings.Contains(text, "#") {
		return false
	}
	switch parsed.Scheme {
	case "https":
		return true
	case "http":
		address, err := netip.ParseAddr(parsed.Hostname())
		return err == nil && address.IsLoopback()
	}
	return false
}
