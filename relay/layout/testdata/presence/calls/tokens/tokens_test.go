package tokens

import (
	"testing"

	"example.com/fixture/vectors"
)

func TestTokens(t *testing.T) {
	vectors.Load(t, "tokens").Run(t, func(t *testing.T, c vectors.Case) {})
}
