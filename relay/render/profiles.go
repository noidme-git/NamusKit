package render

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/gate"
	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/access"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/policy/shape"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// profiles are what the render reads from the instance's profiles: its gate's budget, zero when it runs no gate; and
// what its write policy bounds, nothing when it runs none.
type profiles struct {
	budget budget.Limits
	policy policyLimits
}

// readProfiles reads, from folder, the profiles of the modules the instance runs that the render reads: the gate's,
// with gate.ParseProfile, and the write policy's, with profile.Load and its rules' options.
func readProfiles(in instance.Instance, running modules, folder fs.FS) (profiles, error) {
	read := profiles{policy: unboundedPolicy()}
	if gateModule, runs := running[instance.Gate]; runs {
		parsed, err := readGateProfile(in, gateModule.Profile, folder)
		if err != nil {
			return profiles{}, err
		}
		read.budget = parsed.Budget
	}
	if policyModule, runs := running[instance.Policy]; runs {
		limits, err := readPolicyProfile(policyModule.Profile, folder)
		if err != nil {
			return profiles{}, err
		}
		read.policy = limits
	}
	return read, nil
}

// profileError names the profile at path, by its path in the instance, in err.
func profileError(path string, err error) error {
	return fmt.Errorf("render: the profile %s: %w", path, err)
}

// readGateProfile reads the gate's profile at path in folder, resolving its lists as the instance's scope does.
func readGateProfile(in instance.Instance, path string, folder fs.FS) (gate.Profile, error) {
	data, err := fs.ReadFile(folder, path)
	if err != nil {
		return gate.Profile{}, profileError(path, err)
	}
	parsed, err := gate.ParseProfile(data, in.Scope(path, nil))
	if err != nil {
		return gate.Profile{}, profileError(path, err)
	}
	return parsed, nil
}

// policyLimits are what a write policy bounds of the events it takes, as its profile's rules give them: the kinds it
// takes; each kind's bound on each limit, the strictest its rules give the kind; and the buckets of the rules that pace
// every event a client sends, each the strictest of theirs.
type policyLimits struct {
	taken                                       kindSet
	past, ahead, tags, tagValue, bytes, content perKind
	network, key                                *access.Bucket
}

// unboundedPolicy is a policy that takes every kind and bounds nothing: the relay's, when the instance runs no write
// policy.
func unboundedPolicy() policyLimits {
	return policyLimits{taken: everyKind(), past: perKind{}, ahead: perKind{}, tags: perKind{}, tagValue: perKind{},
		bytes: perKind{}, content: perKind{}}
}

// The names of the rules whose options give the bounds and buckets a relay keeps, as packages shape and access add
// them to a profile's Registry.
const (
	kindsRule = "kinds"
	datesRule = "dates"
	sizeRule  = "size"
	rateRule  = "rate"
)

// readPolicyProfile reads the write policy's profile at path in folder: the whole file strictly, as profile.Load
// reads it, and then the options of each rule that gives a bound or a bucket, as the rule's package defines them.
// It refuses, each at its path in the profile, the faults those rules would refuse in what the render reads of them;
// the policy checks the rest of its profile as it starts.
func readPolicyProfile(path string, folder fs.FS) (policyLimits, error) {
	if _, err := profile.Load(folder, path); err != nil {
		return policyLimits{}, profileError(path, err)
	}
	data, err := fs.ReadFile(folder, path)
	if err != nil {
		return policyLimits{}, profileError(path, err)
	}
	var file struct {
		Rules []struct {
			Rule    string          `json:"rule"`
			Options json.RawMessage `json:"options"`
		} `json:"rules"`
	}
	if err := json.Unmarshal(data, &file); err != nil { // profile.Load took the file, so this takes it too
		return policyLimits{}, profileError(path, err)
	}
	limits := unboundedPolicy()
	read := optionsReader{}
	var rates []access.RateOptions // taken once every kinds rule is read: which events a rate paces needs them all
	for index, entry := range file.Rules {
		read.at = "$.rules[" + strconv.Itoa(index) + "].options"
		read.raw = entry.Options
		switch entry.Rule {
		case kindsRule:
			var options shape.KindsOptions
			if read.decode(&options) {
				limits.taken = limits.taken.only(options.Accept)
			}
		case datesRule:
			var options shape.DatesOptions
			if read.decode(&options) {
				limits.addDates(options, &read)
			}
		case sizeRule:
			var options shape.SizeOptions
			if read.decode(&options) {
				limits.addSizes(options, &read)
			}
		case rateRule:
			var options access.RateOptions
			if read.decode(&options) {
				checkBuckets(options, &read)
				rates = append(rates, options)
			}
		}
	}
	if err := read.refusals.Err(); err != nil {
		return policyLimits{}, profileError(path, err)
	}
	for _, options := range rates {
		limits.addRate(options)
	}
	return limits, nil
}

// optionsReader reads one rule's options at a time, gathering every refusal at its path in the profile.
type optionsReader struct {
	at       string // the options' path in the profile
	raw      json.RawMessage
	refusals strict.Collector
}

// decode reads the options into v strictly, as the rule's package reads them, and reports whether it took them.
// Options the profile leaves out leave v as it is.
func (r *optionsReader) decode(v any) bool {
	if r.raw == nil {
		return true
	}
	err := strict.Decode(r.raw, v)
	if err == nil {
		return true
	}
	if refusals, isErrors := errors.AsType[strict.Errors](err); isErrors {
		for _, refusal := range refusals {
			r.refuse(refusal.Path, refusal.Problem)
		}
	} else {
		r.refuse("$", strict.ValueRefused)
	}
	return false
}

// refuse records problem at path under the options.
func (r *optionsReader) refuse(path string, problem strict.Problem) {
	r.refusals.Refuse(r.at+strings.TrimPrefix(path, "$"), problem)
}

// addDates bounds each kind a dates rule's window lists by the window's past and ahead, in whole seconds as the rule
// counts them. It refuses a window with no past or no ahead with shape.NoDuration, as the rule does.
func (p *policyLimits) addDates(options shape.DatesOptions, read *optionsReader) {
	for index, window := range options.Windows {
		at := "$.windows[" + strconv.Itoa(index) + "]"
		ends := []struct {
			name   string
			given  *config.Duration
			bounds perKind
		}{{"past", window.Past, p.past}, {"ahead", window.Ahead, p.ahead}}
		for _, end := range ends {
			if end.given == nil {
				read.refuse(at+"."+end.name, shape.NoDuration)
				continue
			}
			end.bounds.tighten(window.Kinds, int64(time.Duration(*end.given)/time.Second))
		}
	}
}

// addSizes bounds each kind a size rule's limits list by the limits it gives: its tags, each tag string's bytes, its
// size as JSON, and its content's length, in code points or in bytes, either of which bounds the code points. It
// refuses a count below zero with shape.BadCount, and a content length in no unit or in both with shape.OneUnit, as
// the rule does.
func (p *policyLimits) addSizes(options shape.SizeOptions, read *optionsReader) {
	for index, limits := range options.Limits {
		at := "$.limits[" + strconv.Itoa(index) + "]"
		if count, isGiven := countOf(limits.MaxTags, at+".maxTags", read); isGiven {
			p.tags.tighten(limits.Kinds, count)
		}
		if limits.MaxTagValue != nil {
			p.tagValue.tighten(limits.Kinds, int64(*limits.MaxTagValue))
		}
		if limits.MaxBytes != nil {
			p.bytes.tighten(limits.Kinds, int64(*limits.MaxBytes))
		}
		switch content := limits.MaxContent; {
		case content == nil:
		case (content.Bytes == nil) == (content.CodePoints == nil):
			read.refuse(at+".maxContent", shape.OneUnit)
		case content.Bytes != nil:
			p.content.tighten(limits.Kinds, int64(*content.Bytes))
		default:
			if count, isGiven := countOf(content.CodePoints, at+".maxContent.codepoints", read); isGiven {
				p.content.tighten(limits.Kinds, count)
			}
		}
	}
}

// countOf is a count a rule's options give at path, and whether they give one; it refuses a count below zero with
// shape.BadCount.
func countOf(given *int, path string, read *optionsReader) (int64, bool) {
	switch {
	case given == nil:
		return 0, false
	case *given < 0:
		read.refuse(path, shape.BadCount)
		return 0, false
	}
	return int64(*given), true
}

// checkBuckets refuses a rate rule's bucket whose burst is below 1 with access.BadBurst, and one whose refill isn't
// above zero with access.BadRate, as the rule does.
func checkBuckets(options access.RateOptions, read *optionsReader) {
	for _, bucket := range []struct {
		name  string
		given *access.Bucket
	}{{"network", options.Network}, {"key", options.Key}} {
		if bucket.given == nil {
			continue
		}
		if bucket.given.Burst < 1 {
			read.refuse("$."+bucket.name+".burst", access.BadBurst)
		}
		if !(bucket.given.PerSecond > 0) {
			read.refuse("$."+bucket.name+".perSecond", access.BadRate)
		}
	}
}

// addRate takes a rate rule's buckets as the relay's, when the rule paces every event a client sends: every kind the
// policy takes, once every kinds rule is read, from both IPv4 and IPv6. A rule that paces fewer is a refusal a client
// meets, with its retry, and isn't the relay's to publish.
func (p *policyLimits) addRate(options access.RateOptions) {
	if !p.pacesEveryClientEvent(options) {
		return
	}
	for _, bucket := range []struct {
		given  *access.Bucket
		strict **access.Bucket
	}{{options.Network, &p.network}, {options.Key, &p.key}} {
		if bucket.given == nil {
			continue
		}
		if *bucket.strict == nil {
			given := *bucket.given
			*bucket.strict = &given
			continue
		}
		(*bucket.strict).Burst = min((*bucket.strict).Burst, bucket.given.Burst)
		(*bucket.strict).PerSecond = min((*bucket.strict).PerSecond, bucket.given.PerSecond)
	}
}

// pacesEveryClientEvent reports whether a rate rule with options paces every event a client sends: every kind the
// policy takes, from IPv4 and IPv6 alike.
func (p *policyLimits) pacesEveryClientEvent(options access.RateOptions) bool {
	if len(options.Sources) > 0 && (!slices.Contains(options.Sources, policy.SourceIPv4) ||
		!slices.Contains(options.Sources, policy.SourceIPv6)) {
		return false
	}
	if len(options.Kinds) == 0 {
		return true
	}
	for kind := range p.taken.all() {
		if !slices.Contains(options.Kinds, kind) {
			return false
		}
	}
	return true
}

// perKind is one bound for each kind that has one: the strictest the policy's rules give it.
type perKind map[nostr.Kind]int64

// tighten bounds each of kinds by value, unless it has a stricter bound already.
func (p perKind) tighten(kinds []nostr.Kind, value int64) {
	for _, kind := range kinds {
		if bound, has := p[kind]; !has || value < bound {
			p[kind] = value
		}
	}
}
