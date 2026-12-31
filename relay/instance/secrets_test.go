package instance_test

import (
	"slices"
	"testing"
)

// A folder that's to hold every secret of an instance's, so that one wall keeps them all, holds none of those
// SecretsOutside names.
func TestSecretsOutside(t *testing.T) {
	const folder = "/etc/relay/secrets"
	tests := []struct {
		name, secrets string
		want          []string
	}{
		{"none, with no secrets", `{}`, nil},
		{"none, with each in the folder or one within it",
			`{"tls":"/etc/relay/secrets/tls.key","push":"/etc/relay/secrets/push/signing.key"}`, nil},
		{"each kept elsewhere, by name", `{"tls":"/etc/relay/secrets/tls.key","worker":"/srv/keys/worker.key",` +
			`"audit":"/etc/relay/audit.key"}`, []string{"audit", "worker"}},
		{"one in a folder whose name only starts as the folder's", `{"tls":"/etc/relay/secrets-old/tls.key"}`,
			[]string{"tls"}},
		{"one that is where the folder is to be", `{"tls":"/etc/relay/secrets"}`, []string{"tls"}},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			in, err := parse(t, []byte(edited(t, `{"tls":"/etc/relay/secrets/tls.key"}`, test.secrets)))
			if err != nil {
				t.Fatalf("refused: %v", err)
			}
			if got := in.SecretsOutside(folder); !slices.Equal(got, test.want) {
				t.Errorf("outside %s: %q, want %q", folder, got, test.want)
			}
		})
	}
}
