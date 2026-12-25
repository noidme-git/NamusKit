package instance

// SecretPath is the path of the file that holds one of the instance's secrets: absolute, and clean, as path.Clean
// writes it. A secret's value is never written in an instance file, only this path.
type SecretPath string

// UnmarshalText reads a SecretPath, and refuses any other text, a secret's value written in its place included,
// with BadSecretPath.
func (p *SecretPath) UnmarshalText(text []byte) error {
	if !isAbsoluteClean(string(text)) {
		return BadSecretPath
	}
	*p = SecretPath(text)
	return nil
}
