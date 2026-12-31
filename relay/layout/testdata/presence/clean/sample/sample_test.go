package sample

import (
	"testing"

	"example.com/fixture/vectors"
)

func TestAnAreaTheKitHasntWritten(t *testing.T) {
	vectors.Load(t, "sample").Run(t, func(t *testing.T, c vectors.Case) {})
}
