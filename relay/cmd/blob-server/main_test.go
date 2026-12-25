package main

import (
	"bytes"
	"context"
	"path/filepath"
	"strings"
	"testing"
)

// TestRunRefusesWhatItCantServe: the command exits 2 for arguments it doesn't take, and 1, saying why, for a
// configuration it refuses, before it opens anything.
func TestRunRefusesWhatItCantServe(t *testing.T) {
	dir := t.TempDir()
	broken := filepath.Join(dir, "broken.json")
	writeFile(t, broken, `{"v": 1, "listen": ":8080", "namespaces": [], "extra": true}`)
	tests := []struct {
		name string
		args []string
		code int
		says string
	}{
		{"no configuration", nil, 2, "-config"},
		{"an argument it doesn't take", []string{"-config", broken, "more"}, 2, "-config"},
		{"a flag it doesn't take", []string{"-listen", ":8080"}, 2, "-config"},
		{"a configuration that isn't there", []string{"-config", filepath.Join(dir, "none.json")}, 1,
			"the configuration is refused"},
		{"a configuration it refuses", []string{"-config", broken}, 1, "the configuration is refused"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			var out bytes.Buffer
			if code := run(context.Background(), tc.args, &out); code != tc.code {
				t.Fatalf("run = %d, want %d (%q)", code, tc.code, out.String())
			}
			if !strings.Contains(out.String(), tc.says) {
				t.Errorf("run said %q, want it to say %q", out.String(), tc.says)
			}
		})
	}
}
