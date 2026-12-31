package instance

import (
	"slices"
	"strings"

	"github.com/noidme-git/NamusKit/relay/config"
)

// SecretPath is the path of the file that holds one of the instance's secrets: an absolute path, as
// config.IsAbsolutePath takes one. A secret's value is never written in an instance file, only this path.
type SecretPath string

// UnmarshalText reads a SecretPath, and refuses any other text, a secret's value written in its place included,
// with BadSecretPath.
func (p *SecretPath) UnmarshalText(text []byte) error {
	if !config.IsAbsolutePath(string(text)) {
		return BadSecretPath
	}
	*p = SecretPath(text)
	return nil
}

// SecretsOutside lists, sorted, the names of the instance's secrets whose files are kept outside folder, an absolute
// path (config.IsAbsolutePath): none when a wall around folder keeps every one of them. It gives names alone, as a
// secret's path is for package keyfile to read, and no other.
func (i Instance) SecretsOutside(folder string) []string {
	var outside []string
	for name, file := range i.Secrets {
		if !strings.HasPrefix(string(file), folder+"/") {
			outside = append(outside, name)
		}
	}
	slices.Sort(outside)
	return outside
}
