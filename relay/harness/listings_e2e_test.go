//go:build harness

package harness

import "testing"

// A listing's life on strfry itself: each flow listings_flow_test.go runs on the fake, run on the relay Docker runs.

func TestAListingPostedIsFoundOnStrfry(t *testing.T) { aListingPostedIsFound(t, Start) }

func TestAPhotoIsTakenFromAKnownKeyWithoutExifOnStrfry(t *testing.T) {
	aPhotoIsTakenFromAKnownKeyWithoutExif(t, Start)
}

func TestAHeldListingIsFoundOnceApprovedOnStrfry(t *testing.T) {
	aHeldListingIsFoundOnceApproved(t, Start)
}
