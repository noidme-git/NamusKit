package instance

import "github.com/noidme-git/NamusKit/relay/strict"

// What an instance file is refused with, beyond strict's and config's refusals. Each says what the value must be,
// never what it was.
const (
	// UnsupportedVersion is a "v" this package doesn't read.
	UnsupportedVersion strict.Problem = `not a version this reader takes: "v" is 1`
	// Missing is a value the instance must give and doesn't.
	Missing strict.Problem = "required"
	// Repeated is a value given again where each must be different: a hostname, a module, a port, a route, an app,
	// an event kind in the relay's prunes, or the canaries' refused kind, given as their accepted one.
	Repeated strict.Problem = "given more than once"
	// BadName is a name that isn't a plain name, as config.IsName takes one: 1 to 64 ASCII letters, digits, ".",
	// "_" and "-", starting with a letter or a digit.
	BadName strict.Problem = `not a name: 1 to 64 ASCII letters, digits, ".", "_" and "-", starting with a letter or digit`
	// BadHostname is a hostname that isn't a lower-case DNS name of two or more labels, the last not all digits, as
	// an IPv4 address's is.
	BadHostname strict.Problem = `not a hostname: two or more lower-case labels of letters, digits and "-", joined by dots, ` +
		`the last not all digits`
	// BadSecretPath is a secret's path that isn't absolute and clean. A secret's value, written where its path
	// belongs, is refused with it, or with config.InlineKey when it's shaped like a key.
	BadSecretPath strict.Problem = `not a secret's path: an absolute, clean path to the file that holds it`
	// BadProfilePath is a profile's path that isn't a relative path inside the instance's folder, as
	// config.IsRelativePath takes one.
	BadProfilePath strict.Problem = `not a profile's path: plain names joined by slashes, inside the instance's folder`
	// BadCataloguePath is the write policy's catalogue's path that isn't a relative path inside the instance's
	// folder, as config.IsRelativePath takes one.
	BadCataloguePath strict.Problem = `not a catalogue's path: plain names joined by slashes, inside the instance's folder`
	// BadStatePath is a state file's path, in a backup's files, that isn't absolute and clean.
	BadStatePath strict.Problem = "not a state file's path: an absolute, clean path"
	// BadTarget is a backup target that isn't an https link without credentials, or an absolute, clean folder.
	BadTarget strict.Problem = "not a backup target: an https link with no credentials in it, or an absolute, clean folder"
	// BadKind is a number that isn't an event kind: 0 to 65535.
	BadKind strict.Problem = "not an event kind: 0 to 65535"
	// BadBackupKind is a backup's kind that no backup keeps: gift wraps (kind 1059), whose p tags name who each was
	// for.
	BadBackupKind strict.Problem = "not a kind a backup keeps: any kind but gift wraps (1059)"
	// NotTaken is a field the module it's given for doesn't take, such as a port for a module that doesn't
	// listen.
	NotTaken strict.Problem = "a field this module doesn't take"
	// BadPort is a port that isn't 1 to 65535.
	BadPort strict.Problem = "not a port: 1 to 65535"
	// UnknownHostname is a route's hostname the instance doesn't list in its hostnames.
	UnknownHostname strict.Problem = "a hostname the instance doesn't list"
	// BadRoutePath is a route's path that isn't "/" and clean path elements.
	BadRoutePath strict.Problem = `not a route's path: "/" and clean path elements, with no query`
	// MissingRetention is a store that keeps personal data, given no retention.
	MissingRetention strict.Problem = "a retention is required: this store keeps personal data"
	// UnknownModule is a module this format doesn't know.
	UnknownModule strict.Problem = "not a module: relay, gate, policy, search, blob, push or moderation"
	// BadDataFolder is a module's data folder that isn't an absolute, clean path other than the root.
	BadDataFolder strict.Problem = "not a data folder: an absolute, clean path, other than the root"
	// SharedDataFolder is a module's data folder that is another module's, or holds it, or sits inside it.
	SharedDataFolder strict.Problem = "a data folder another module's is, holds or sits inside: each module keeps its data apart"
	// BadVersion is a pinned release's version that isn't a plain name, as config.IsName takes one.
	BadVersion strict.Problem = `not a version: 1 to 64 ASCII letters, digits, ".", "_" and "-", starting with a letter or digit`
	// BadCommit is a pinned release's commit that isn't the full ID git gives a commit.
	BadCommit strict.Problem = "not a commit: the 40 lower-case hexadecimal digits git names a commit by"
)
