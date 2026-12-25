package geo

import (
	"testing"

	kit "example.com/fixture/vectors"
)

func TestCovering(t *testing.T) {
	kit.Require(t, "geohash").Where(t, "operation", "covering").Run(t, func(t *testing.T, c kit.Case) {})
}
