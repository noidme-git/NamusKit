package rights_test

import (
	"errors"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/noidme-git/NamusKit/relay/rights"
	"github.com/noidme-git/NamusKit/relay/testkit"
)

// FuzzVerify reads any bytes as an erasure order, signed by the rights system's key for this receiver, and holds
// Verify to what Erasures promises: OutsideWindow, or a refusal within strict's bounds (testkit.CheckRefusal), and the
// zero Erasure with either; and an order it takes, whose ID is 1 to 128 ASCII letters, digits, and - _ . or :, whose
// key is 64 lowercase hex digits, and whose date is in UTC, within the window of now. The same order signed for
// another receiver, or with its signature in capitals, is WrongSignature, and reads nothing. Its seeds hold every
// signed order a unit table reads.
func FuzzVerify(f *testing.F) {
	now := openedAt()
	testkit.CheckSeeds(f, f.Name(), orderAt(now))
	orderID, key := regexp.MustCompile(`^[A-Za-z0-9_.:-]{1,128}$`), regexp.MustCompile(`^[0-9a-f]{64}$`)
	f.Fuzz(func(t *testing.T, order []byte) {
		e := erasures(t)
		signature := signOrder(testKey("rights system"), receiver, order)
		for _, wrong := range []string{signOrder(testKey("rights system"), "wss://other.example.net", order),
			strings.ToUpper(signature)} {
			if erasure, err := e.Verify(order, wrong, now); !errors.Is(err, rights.WrongSignature) ||
				erasure != (rights.Erasure{}) {
				t.Errorf("took an order signed wrongly: %+v, %v", erasure, err)
			}
		}
		erasure, err := e.Verify(order, signature, now)
		if err != nil {
			if !errors.Is(err, rights.OutsideWindow) {
				testkit.CheckRefusal(t, err)
			}
			if erasure != (rights.Erasure{}) {
				t.Errorf("refused an order, giving %+v", erasure)
			}
			return
		}
		window := 5 * time.Minute
		if !orderID.MatchString(erasure.ID) || !key.MatchString(erasure.Key) || erasure.At.Location() != time.UTC ||
			erasure.At.Before(now.Add(-window)) || erasure.At.After(now.Add(window)) {
			t.Errorf("took the order %+v", erasure)
		}
	})
}
