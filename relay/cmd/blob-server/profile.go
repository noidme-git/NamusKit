package main

import (
	"time"

	"github.com/noidme-git/NamusKit/relay/blob"
	"github.com/noidme-git/NamusKit/relay/blobauth"
	"github.com/noidme-git/NamusKit/relay/blobauth/quota"
	"github.com/noidme-git/NamusKit/relay/bloblife"
	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/ratelimit"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// profileVersion is the version of the profile format this server reads.
const profileVersion = 1

// profile is a namespace's profile, as its file gives it: what its blobs must be; how they're checked, kept and
// deleted; who may upload and report them, and how much. Every value is the app's choice; where a profile leaves out
// a bound, a neutral default stands, as each field says.
type profile struct {
	// V is the profile format's version.
	V int `json:"v"`
	// Rules are what the namespace's blobs must be.
	Rules blob.Rules `json:"rules"`
	// Safety is how its blobs are checked before they're served.
	Safety safetyProfile `json:"safety"`
	// Retention is when the clock deletes its blobs.
	Retention retentionProfile `json:"retention"`
	// MaxOwners is the most owners a blob has; zero keeps bloblife's default.
	MaxOwners int `json:"maxOwners"`
	// Reports lets anyone report its blobs (BUD-09).
	Reports bool `json:"reports"`
	// ReportPace is how many reports each network may send, where the namespace takes reports; a network's pace it
	// leaves out is the server's (defaultReportPace).
	ReportPace reportPaceProfile `json:"reportPace"`
	// Uploaders says which keys may upload.
	Uploaders uploaders `json:"uploaders"`
	// Known is how the namespace's relay comes to know a key, for relayKnown uploaders.
	Known knownProfile `json:"known"`
	// Auth bounds the authorizations it takes (BUD-11).
	Auth authProfile `json:"auth"`
	// Quota is what each key and each network may upload a day, and the most it stores.
	Quota quotaProfile `json:"quota"`
	// Sweep is how often retention runs, and which events name its blobs.
	Sweep sweepProfile `json:"sweep"`
	// Words are the namespace's own words for its refusals by a rule, by their id, as "blob.metadata", in place of
	// the server's; for an id they leave out, the server's.
	//
	// Bound: fixed, the profile's, read as the server starts.
	Words refusalWords `json:"words"`
}

// safetyProfile is how a namespace's blobs are checked before they're served (bloblife's Policy).
type safetyProfile struct {
	// ServePending serves a blob before a classifier finds it clean: for sealed bytes, which no one checks.
	ServePending bool `json:"servePending"`
	// Classes names the clock class of a ticket about a blob by its label.
	//
	// Bound: fixed, the profile's, read as the server starts.
	Classes map[string]string `json:"classes"`
	// DefaultClass is the clock class of a ticket whose label Classes doesn't name.
	DefaultClass string `json:"defaultClass"`
	// RetryFirst is the wait after a check that reached no verdict; zero keeps bloblife's default.
	RetryFirst config.Duration `json:"retryFirst"`
	// RetryLongest is the longest wait between checks; zero keeps bloblife's default.
	RetryLongest config.Duration `json:"retryLongest"`
}

// retentionProfile is when the clock deletes a namespace's blobs; zero for never.
type retentionProfile struct {
	// OrphanAfter deletes a blob no live event named this long after its last upload.
	OrphanAfter config.Duration `json:"orphanAfter"`
	// UnusedAfter deletes a blob no live event has named for this long.
	UnusedAfter config.Duration `json:"unusedAfter"`
	// Lifetime deletes a blob this long after its first upload.
	Lifetime config.Duration `json:"lifetime"`
}

// authProfile bounds the authorizations a namespace takes (blobauth's Config).
type authProfile struct {
	// MaxLife is the longest an authorization may last from the time of its check.
	MaxLife config.Duration `json:"maxLife"`
	// ClockAhead is how far a client's clock may run ahead of the server's.
	ClockAhead config.Duration `json:"clockAhead"`
	// MaxRemembered is the most authorizations remembered at once; zero keeps blobauth's default.
	MaxRemembered int `json:"maxRemembered"`
}

// quotaProfile is what a namespace's uploaders may upload (quota's Config).
type quotaProfile struct {
	// Allowances are each scope's daily bytes and blobs, and its uploads at once.
	Allowances []allowanceProfile `json:"allowances"`
	// MaxStoredBytes is the most bytes the namespace stores; zero doesn't cap them.
	MaxStoredBytes config.Size `json:"maxStoredBytes"`
	// MaxStoredBlobs is the most blobs the namespace stores, whatever their size, which bounds the record of each
	// that its index keeps in memory; zero keeps defaultMaxStoredBlobs.
	MaxStoredBlobs int `json:"maxStoredBlobs"`
	// MaxEntries is the most daily buckets kept at once; zero keeps ratelimit's default.
	MaxEntries int `json:"maxEntries"`
}

// allowanceProfile is what each ID of one scope may upload (quota's Allowance); zero doesn't limit a measure.
type allowanceProfile struct {
	// Scope is whose allowance it is: "key", "net64", "net48" or "all".
	Scope ratelimit.Scope `json:"scope"`
	// BytesPerDay is each one's daily bytes.
	BytesPerDay config.Size `json:"bytesPerDay"`
	// BlobsPerDay is each one's daily blobs.
	BlobsPerDay int `json:"blobsPerDay"`
	// AtOnce is the uploads each may have going at once.
	AtOnce int `json:"atOnce"`
}

// sweepProfile is how retention runs over a namespace's blobs (blobstore's Sweeper).
type sweepProfile struct {
	// Every is how often it runs; zero keeps blobstore's default.
	Every config.Duration `json:"every"`
	// Kinds are the kinds of the events that name the namespace's blobs; none reads every event.
	Kinds []nostr.Kind `json:"kinds"`
}

// uploaders names which keys may upload to a namespace.
type uploaders string

// The uploaders a profile names.
const (
	// uploadersAnyone lets any key upload, as a namespace for sealed bytes in transit does.
	uploadersAnyone uploaders = "any"
	// uploadersRelayKnown lets the keys the namespace's relay knows upload, as a namespace for public images does, so
	// no one stores blobs there who hasn't taken part on the relay.
	uploadersRelayKnown uploaders = "relayKnown"
)

// What a profile's uploaders are refused with.
const (
	// badUploaders is text that doesn't name the uploaders a profile may give.
	badUploaders strict.Problem = `not the uploaders: "any" or "relayKnown"`
	// noUploaders is a profile that doesn't say who may upload.
	noUploaders strict.Problem = "no uploaders: a profile names who may upload"
)

// What a profile's known keys are refused with.
const (
	// knownForOthers is known keys given to uploaders that don't ask the relay.
	knownForOthers strict.Problem = `known keys for uploaders that don't ask the relay: "known" is for "relayKnown"`
	// belowZero is a bound below zero.
	belowZero strict.Problem = "below zero"
	// noKnownKeys is relayKnown uploaders for a namespace with neither its relay nor known keys of its own.
	noKnownKeys strict.Problem = `uploaders "relayKnown" need the namespace's relay, to know its keys from`
)

// UnmarshalText reads the uploaders a profile names, and refuses any other text with badUploaders.
func (u *uploaders) UnmarshalText(text []byte) error {
	switch named := uploaders(text); named {
	case uploadersAnyone, uploadersRelayKnown:
		*u = named
		return nil
	}
	return badUploaders
}

// checkUploaders refuses a profile that names no uploaders, that gives known keys to uploaders that don't ask the
// relay, or a bound on them below zero, each refusal at its path.
func (p profile) checkUploaders() error {
	var refusals strict.Collector
	if p.Uploaders == "" {
		refusals.Refuse("$.uploaders", noUploaders)
	}
	if p.Uploaders != uploadersRelayKnown && p.Known.given() {
		refusals.Refuse("$.known", knownForOthers)
	}
	if p.Known.MaxKeys < 0 {
		refusals.Refuse("$.known.maxKeys", belowZero)
	}
	return refusals.Err()
}

// build is the blobauth.Uploaders the profile names: for relayKnown, the keys known says the relay knows, which it
// needs.
func (u uploaders) build(known contract.KnownKeys) (blobauth.Uploaders, error) {
	switch u {
	case uploadersAnyone:
		return blobauth.Anyone(), nil
	case uploadersRelayKnown:
		if known == nil {
			return nil, noKnownKeys
		}
		return blobauth.RelayKnown(known), nil
	}
	return nil, noUploaders
}

// policy is the namespace's policy for its blobs' lives.
func (p profile) policy() bloblife.Policy {
	return bloblife.Policy{
		ServePending: p.Safety.ServePending,
		Classes:      p.Safety.Classes,
		DefaultClass: p.Safety.DefaultClass,
		Reports:      p.Reports,
		RetryFirst:   time.Duration(p.Safety.RetryFirst),
		RetryLongest: time.Duration(p.Safety.RetryLongest),
		OrphanAfter:  time.Duration(p.Retention.OrphanAfter),
		UnusedAfter:  time.Duration(p.Retention.UnusedAfter),
		Lifetime:     time.Duration(p.Retention.Lifetime),
		MaxOwners:    p.MaxOwners,
	}
}

// authConfig is the namespace's check of authorizations, for the servers its hosts name, with the keys known says
// its relay knows for relayKnown uploaders.
func (p profile) authConfig(hosts []string, known contract.KnownKeys) (blobauth.Config, error) {
	uploaders, err := p.Uploaders.build(known)
	if err != nil {
		return blobauth.Config{}, err
	}
	return blobauth.Config{Servers: hosts, MaxLife: time.Duration(p.Auth.MaxLife),
		ClockAhead: time.Duration(p.Auth.ClockAhead), MaxRemembered: p.Auth.MaxRemembered, Uploaders: uploaders}, nil
}

// defaultMaxStoredBlobs is the most blobs a namespace stores when its profile gives no bound: its index keeps a record
// of each in memory, a few hundred bytes, so some hundreds of megabytes in all.
const defaultMaxStoredBlobs = 1_000_000

// quotaConfig is the namespace's quota, which caps the blobs it stores at defaultMaxStoredBlobs when the profile
// gives no cap.
func (p profile) quotaConfig() quota.Config {
	allowances := make([]quota.Allowance, 0, len(p.Quota.Allowances))
	for _, a := range p.Quota.Allowances {
		allowances = append(allowances, quota.Allowance{Scope: a.Scope, BytesPerDay: int(a.BytesPerDay),
			BlobsPerDay: a.BlobsPerDay, AtOnce: a.AtOnce})
	}
	maxBlobs := p.Quota.MaxStoredBlobs
	if maxBlobs == 0 {
		maxBlobs = defaultMaxStoredBlobs
	}
	return quota.Config{Allowances: allowances, MaxStoredBytes: int64(p.Quota.MaxStoredBytes),
		MaxStoredBlobs: maxBlobs, MaxEntries: p.Quota.MaxEntries}
}
