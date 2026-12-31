package fold

import (
	"testing"

	"example.com/fixture/vectors"
)

func TestFold(t *testing.T) {
	vectors.Require(t, "fold").Run(t, func(t *testing.T, c vectors.Case) {})
}
