package render

import (
	"encoding/json"
	"fmt"
	"io/fs"
	"slices"
	"time"

	"github.com/noidme-git/NamusKit/relay/catalogue"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/gate"
	"github.com/noidme-git/NamusKit/relay/gate/budget"
	"github.com/noidme-git/NamusKit/relay/instance"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/policy"
	"github.com/noidme-git/NamusKit/relay/policy/access"
	"github.com/noidme-git/NamusKit/relay/policy/profile"
	"github.com/noidme-git/NamusKit/relay/policy/rules"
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
// with gate.ParseProfile, and the write policy's, as its plugin builds it (readPolicyProfile).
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
		limits, err := readPolicyProfile(policyModule, running.has(instance.Moderation), folder)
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

// readPolicyProfile reads the write policy's profile in folder and builds it as its plugin, relay-policy, does: with
// every rule package's rules (rules.Registry), the catalogue in force policy names (readCatalogue), and ticket drafts
// when takesDrafts, when the instance runs a moderation worker, whose spool the plugin the render writes is given. So
// it refuses, each at its path in the profile, every fault that would keep the plugin from starting, which would have
// strfry refuse every event a client sends. Then it reads what the rules that give a bound or a bucket give, from
// their options, as their packages define them.
func readPolicyProfile(policy instance.Module, takesDrafts bool, folder fs.FS) (policyLimits, error) {
	path := policy.Profile
	loaded, err := profile.Load(folder, path)
	if err != nil {
		return policyLimits{}, profileError(path, err)
	}
	inForce, err := readCatalogue(policy.Catalogue, folder)
	if err != nil {
		return policyLimits{}, err
	}
	var drafts func(contract.TicketDraft)
	if takesDrafts {
		drafts = func(contract.TicketDraft) {} // no event reaches the rules built here, so none opens a draft
	}
	if _, err := profile.Build(loaded, profile.Deps{Rules: rules.Registry(inForce, drafts)}); err != nil {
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
	var rates []access.RateOptions // taken once every kinds rule is read: which events a rate paces needs them all
	for _, entry := range file.Rules {
		var err error // profile.Build took each rule's options, so each decodes as its rule decoded it
		switch entry.Rule {
		case kindsRule:
			var options shape.KindsOptions
			if err = decodeOptions(entry.Options, &options); err == nil {
				limits.taken = limits.taken.only(options.Accept)
			}
		case datesRule:
			var options shape.DatesOptions
			if err = decodeOptions(entry.Options, &options); err == nil {
				limits.addDates(options)
			}
		case sizeRule:
			var options shape.SizeOptions
			if err = decodeOptions(entry.Options, &options); err == nil {
				limits.addSizes(options)
			}
		case rateRule:
			var options access.RateOptions
			if err = decodeOptions(entry.Options, &options); err == nil {
				rates = append(rates, options)
			}
		}
		if err != nil {
			return policyLimits{}, profileError(path, err)
		}
	}
	for _, options := range rates {
		limits.addRate(options)
	}
	return limits, nil
}

// readCatalogue reads the catalogue in force at path in folder, as the plugin reads the one --catalogue names as it
// starts, at whatever edition it is (catalogue.Parse); nil when the instance names none.
func readCatalogue(path string, folder fs.FS) (*catalogue.Catalogue, error) {
	if path == "" {
		return nil, nil
	}
	data, err := fs.ReadFile(folder, path)
	if err != nil {
		return nil, fmt.Errorf("render: the catalogue %s: %w", path, err)
	}
	inForce, err := catalogue.Parse(data, 0)
	if err != nil {
		return nil, fmt.Errorf("render: the catalogue %s: %w", path, err)
	}
	return inForce, nil
}

// decodeOptions reads a rule's options into v strictly, as the rule's package reads them. Options the profile leaves
// out leave v as it is.
func decodeOptions(raw json.RawMessage, v any) error {
	if raw == nil {
		return nil
	}
	return strict.Decode(raw, v)
}

// addDates bounds each kind a dates rule's window lists by the window's past and ahead, in whole seconds as the rule
// counts them. The rule takes no window that leaves either out.
func (p *policyLimits) addDates(options shape.DatesOptions) {
	for _, window := range options.Windows {
		for _, end := range []struct {
			given  *config.Duration
			bounds perKind
		}{{window.Past, p.past}, {window.Ahead, p.ahead}} {
			if end.given != nil {
				end.bounds.tighten(window.Kinds, int64(time.Duration(*end.given)/time.Second))
			}
		}
	}
}

// addSizes bounds each kind a size rule's limits list by the limits it gives: its tags, each tag string's bytes, its
// size as JSON, and its content's length, in code points or in bytes, either of which bounds the code points. The
// rule takes no count below zero, and a content length in one unit alone.
func (p *policyLimits) addSizes(options shape.SizeOptions) {
	for _, limits := range options.Limits {
		if limits.MaxTags != nil {
			p.tags.tighten(limits.Kinds, int64(*limits.MaxTags))
		}
		if limits.MaxTagValue != nil {
			p.tagValue.tighten(limits.Kinds, int64(*limits.MaxTagValue))
		}
		if limits.MaxBytes != nil {
			p.bytes.tighten(limits.Kinds, int64(*limits.MaxBytes))
		}
		switch content := limits.MaxContent; {
		case content == nil:
		case content.Bytes != nil:
			p.content.tighten(limits.Kinds, int64(*content.Bytes))
		case content.CodePoints != nil:
			p.content.tighten(limits.Kinds, int64(*content.CodePoints))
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
