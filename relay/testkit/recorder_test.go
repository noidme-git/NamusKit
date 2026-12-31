package testkit_test

import (
	"fmt"
	"testing"
)

// recorder is a test that keeps what a helper reports, rather than failing, so a test can read what Never.Check or a
// seed check reported.
type recorder struct {
	testing.TB
	reported []string
}

// Helper does nothing: a recorder marks no frames.
func (r *recorder) Helper() {}

// Errorf keeps the report.
func (r *recorder) Errorf(format string, values ...any) {
	r.reported = append(r.reported, fmt.Sprintf(format, values...))
}
