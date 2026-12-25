package main

import (
	"os"
	"path/filepath"

	"github.com/noidme-git/NamusKit/relay/config"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// configVersion is the version of the configuration this command reads.
const configVersion = 1

// modctlConfig is the command's configuration: the command that opens a session with the worker, and the files of
// the member's key and of the evidence key's private half. It names files and holds no key.
type modctlConfig struct {
	// V is the configuration's version, 1.
	V int `json:"v"`
	// SSH is the command that opens a session with the worker's staff channel: the ssh program's absolute path, then
	// its arguments, the worker's host among them, such as ["/usr/bin/ssh", "-T", "staff@mod.example.org"]. The
	// worker's account runs the bridge as the member's forced command, so it names none.
	SSH []string `json:"ssh"`
	// Key is the path of the file that holds the member's signing key, 64 hex digits or an nsec, beside the
	// configuration when it's relative.
	Key string `json:"key"`
	// Evidence is the path of the file that holds the evidence key's private half, 64 hex digits, which opens the
	// records the worker keeps sealed to the key, beside the configuration when it's relative; empty for none.
	Evidence string `json:"evidence"`
}

// What a configuration is refused with, beside strict's own refusals, and what a sealed record is when it names no
// evidence key. Each says what's wrong, never with what.
const (
	unknownVersion     strict.Problem = `a version this command doesn't read: "v" is 1`
	noSSH              strict.Problem = "no ssh command: the ssh program, by its absolute path, then its arguments"
	notAbsolute        strict.Problem = "not an absolute path: the ssh program is never looked for on a PATH"
	noKey              strict.Problem = "no key: the path of the file that holds the member's signing key"
	noEvidenceKeyNamed strict.Problem = "the configuration names no evidence key, whose private half opens a record " +
		"sealed to it"
)

// readConfig reads the configuration file at path, strictly, refusing a key written in it, and refuses one that
// breaks its rules, saying where. The paths of the key files come back as paths the command opens: beside the
// configuration when they're relative.
func readConfig(path string) (modctlConfig, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return modctlConfig{}, err
	}
	var c modctlConfig
	if err := strict.DecodeFile(data, &c, config.RefuseInlineKeys()); err != nil {
		return modctlConfig{}, err
	}
	var refusals strict.Collector
	if c.V != configVersion {
		refusals.Refuse("$.v", unknownVersion)
	}
	switch {
	case len(c.SSH) == 0:
		refusals.Refuse("$.ssh", noSSH)
	case !filepath.IsAbs(c.SSH[0]):
		refusals.Refuse("$.ssh[0]", notAbsolute)
	}
	if c.Key == "" {
		refusals.Refuse("$.key", noKey)
	}
	if err := refusals.Err(); err != nil {
		return modctlConfig{}, err
	}
	c.Key = beside(path, c.Key)
	if c.Evidence != "" {
		c.Evidence = beside(path, c.Evidence)
	}
	return c, nil
}

// beside is path as the command opens it: as it is when it's absolute, else in the folder of the file from.
func beside(from, path string) string {
	if filepath.IsAbs(path) {
		return path
	}
	return filepath.Join(filepath.Dir(from), path)
}
