package instance

import (
	"net/netip"
	"slices"
	"strconv"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// Version is the version of the instance file format this package reads, its "v".
const Version = 1

// The largest event kind, as NIP-01 numbers them.
const largestKind = 65535

// Instance is one deployment of the relay's modules, as its file gives it.
type Instance struct {
	// V is the file format's version: Version.
	V int `json:"v"`
	// Name names the instance, as a plain name.
	Name string `json:"name"`
	// Host is the machine the instance runs on.
	Host Host `json:"host"`
	// Hostnames lists the hostnames the instance answers on, each once.
	Hostnames []string `json:"hostnames"`
	// Modules lists the modules the instance runs: at least one.
	Modules []Module `json:"modules"`
	// Backup is where the instance's backups go, or nil when it keeps none.
	Backup *Backup `json:"backup"`
	// Canaries is how the monitor checks the instance, or nil when nothing monitors it.
	Canaries *Canaries `json:"canaries"`
	// Secrets maps each secret's name, as a profile's "#secret:name" gives it, to the path of the file that holds
	// its value.
	Secrets map[string]SecretPath `json:"secrets"`
}

// Host is the machine an instance runs on, as its provider names it.
type Host struct {
	// Provider names the hosting provider.
	Provider string `json:"provider"`
	// Region names the provider's region the machine is in.
	Region string `json:"region"`
	// Size names the provider's size of the machine.
	Size string `json:"size"`
	// Addresses lists the machine's IP addresses, when the instance gives them.
	Addresses []netip.Addr `json:"addresses"`
}

// Backup is where an instance's backups go.
type Backup struct {
	// Target is an https link to the storage that takes them, with no credentials in it, or an absolute folder on
	// the host.
	Target string `json:"target"`
	// Credentials names the secret that holds the storage's credentials, or is zero when it needs none.
	Credentials config.Secret `json:"credentials"`
}

// Canaries is how the monitor checks an instance.
type Canaries struct {
	// Every is how often the monitor runs its checks.
	Every config.Duration `json:"every"`
	// Accepted is a kind the relay accepts and stores, which a canary writes with a short expiry and reads back, or
	// nil: never one relays pass on and never store, 20000 to 29999.
	Accepted *int `json:"accepted"`
	// Refused is a kind the relay refuses, which a canary expects its profile's refusal for, or nil.
	Refused *int `json:"refused"`
	// Listing is the listing a canary lists on the relay and then looks for on the search relay, or nil.
	Listing *CanaryListing `json:"listing"`
	// Key names the secret that holds the monitor's own key, which signs its canaries' events and logins and the
	// alerts it sends by gift wrap, or is zero; the monitor runs only with one.
	Key config.Secret `json:"key"`
	// Alerts is where the monitor tells the instance's operator of its canaries' changes of state, or nil; the
	// monitor runs only with one.
	Alerts *Alerts `json:"alerts"`
}

// Parse reads an instance file. It refuses, with strict.Errors listing every refusal at its JSON path within the
// bounds a strict.Collector keeps, a file strict refuses, a value shaped like a key wherever it stands
// (config.InlineKey), and a file that breaks one of the format's rules.
func Parse(data []byte) (Instance, error) {
	var read Instance
	if err := strict.DecodeFile(data, &read, config.RefuseInlineKeys()); err != nil {
		return Instance{}, err
	}
	var check checker
	read.check(&check)
	if err := check.refusals.Err(); err != nil {
		return Instance{}, err
	}
	return read, nil
}

// Scope is what one of the instance's profiles resolves its references against: the profile's path and sets, and
// the instance's secrets.
func (i Instance) Scope(profile string, sets []string) config.Scope {
	secrets := make(map[string]string, len(i.Secrets))
	for name, file := range i.Secrets {
		secrets[name] = string(file)
	}
	return config.Scope{Profile: profile, Sets: sets, Secrets: secrets}
}

// checker collects an instance's refusals, within the bounds a strict.Collector keeps.
type checker struct {
	refusals strict.Collector
}

// refuse records a problem at a JSON path, unless the refusals are full.
func (c *checker) refuse(path string, problem strict.Problem) {
	c.refusals.Refuse(path, problem)
}

// isFull reports whether the refusals take no more, so that a check over a list stops there.
func (c *checker) isFull() bool {
	return c.refusals.IsFull()
}

// required refuses an empty value with Missing, and reports whether it was given.
func (c *checker) required(path, value string) bool {
	if value == "" {
		c.refuse(path, Missing)
	}
	return value != ""
}

// kind refuses a number that isn't an event kind.
func (c *checker) kind(path string, kind int) {
	if kind < 0 || kind > largestKind {
		c.refuse(path, BadKind)
	}
}

// check checks every part of the instance against the format's rules.
func (i Instance) check(c *checker) {
	if i.V != Version {
		c.refuse("$.v", UnsupportedVersion)
	}
	if c.required("$.name", i.Name) && !isName(i.Name) {
		c.refuse("$.name", BadName)
	}
	c.required("$.host.provider", i.Host.Provider)
	c.required("$.host.region", i.Host.Region)
	c.required("$.host.size", i.Host.Size)
	for index, address := range i.Host.Addresses {
		if c.isFull() {
			break
		}
		if !address.IsValid() {
			c.refuse("$.host.addresses"+item(index), Missing)
		}
	}
	if len(i.Hostnames) == 0 {
		c.refuse("$.hostnames", Missing)
	}
	for index, hostname := range i.Hostnames {
		if c.isFull() {
			break
		}
		switch {
		case !isHostname(hostname):
			c.refuse("$.hostnames"+item(index), BadHostname)
		case slices.Contains(i.Hostnames[:index], hostname):
			c.refuse("$.hostnames"+item(index), Repeated)
		}
	}
	i.checkModules(c)
	if i.Backup != nil {
		i.checkBackup(c)
	}
	if i.Canaries != nil {
		i.Canaries.check(c, i.Scope("", nil))
	}
	i.checkSecrets(c)
}

// checkBackup checks the backup's target, and that the secret its credentials name is one the instance names.
func (i Instance) checkBackup(c *checker) {
	if c.required("$.backup.target", i.Backup.Target) && !isTarget(i.Backup.Target) {
		c.refuse("$.backup.target", BadTarget)
	}
	if i.Backup.Credentials != (config.Secret{}) {
		if _, err := i.Scope("", nil).SecretPath(i.Backup.Credentials); err != nil {
			c.refuse("$.backup.credentials", config.UnknownSecret)
		}
	}
}

// check checks the monitor's interval, kinds, listing, key and alerts, against the instance's secrets.
func (k Canaries) check(c *checker, secrets config.Scope) {
	if k.Listing != nil {
		k.Listing.check(c, "$.canaries.listing")
	}
	if k.Every <= 0 {
		c.refuse("$.canaries.every", Missing)
	}
	if k.Accepted != nil {
		c.kind("$.canaries.accepted", *k.Accepted)
		if nostr.Kind(*k.Accepted).Class() == nostr.Ephemeral {
			c.refuse("$.canaries.accepted", NotStored)
		}
	}
	if k.Refused != nil {
		c.kind("$.canaries.refused", *k.Refused)
	}
	c.knownSecret("$.canaries.key", k.Key, secrets)
	if k.Alerts != nil {
		k.Alerts.check(c, "$.canaries.alerts", secrets)
	}
}

// checkSecrets refuses a secret's name that a profile's "#secret:name" can't give. The name stays out of the
// refusal's path.
func (i Instance) checkSecrets(c *checker) {
	names := make([]string, 0, len(i.Secrets))
	for name := range i.Secrets {
		names = append(names, name)
	}
	slices.Sort(names)
	for _, name := range names {
		if c.isFull() {
			break
		}
		var secret config.Secret
		if secret.UnmarshalText([]byte("#secret:"+name)) != nil {
			c.refuse("$.secrets", BadName)
		}
	}
}

// item renders an array's index as a step of a JSON path.
func item(index int) string {
	return "[" + strconv.Itoa(index) + "]"
}

// isTarget reports whether text is a backup target: an https link to a host, with no credentials, query or
// fragment, or an absolute, clean folder.
func isTarget(text string) bool {
	return isAbsoluteClean(text) || isLink(text, "https")
}
