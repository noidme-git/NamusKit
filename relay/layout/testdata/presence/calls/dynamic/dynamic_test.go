package dynamic

import (
	"testing"

	"example.com/fixture/vectors"
)

func TestEveryArea(t *testing.T) {
	for _, area := range []string{"fold"} {
		vectors.Require(t, area)
	}
	vectors.Require(t, "fo"+"ld")
}
