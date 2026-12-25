//go:build harness

package harness

import (
	"context"
	"path/filepath"
	"testing"
)

func TestTheTreePassesThePublishGuardAndTheNamesTest(t *testing.T) {
	root, err := filepath.Abs(filepath.Join("..", ".."))
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), buildWithin)
	defer cancel()
	if err := checkTree(ctx, execRunner{}, root); err != nil {
		t.Error(err)
	}
}
