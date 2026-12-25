package atom

import "testing"

// seen is a test's own state, which the rule leaves to tests.
var seen int

func TestCount(t *testing.T) {
	seen = Count(3)
	if seen != 3 {
		t.Errorf("counted %d, want 3", seen)
	}
}
