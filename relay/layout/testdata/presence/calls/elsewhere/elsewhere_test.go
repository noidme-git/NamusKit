package elsewhere

import (
	"testing"

	vectors "example.com/fixture/other"
)

func TestFold(t *testing.T) {
	vectors.Require(t, "fold")
}
