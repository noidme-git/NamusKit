package atom

import (
	"os"
	"testing"
	"time"
)

func TestFixture(t *testing.T) {
	_ = time.Now()
	_, _ = os.ReadFile("fixture")
}
