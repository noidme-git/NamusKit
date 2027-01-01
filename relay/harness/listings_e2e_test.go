//go:build harness

package harness

import "testing"

// A listing's life on strfry itself: each flow listings_flow_test.go and listings_removal_test.go run on the
// fake, run on the relay Docker runs.

func TestAListingPostedIsFoundOnStrfry(t *testing.T) { aListingPostedIsFound(t, Start) }

func TestAPhotoIsTakenFromAKnownKeyWithoutExifOnStrfry(t *testing.T) {
	aPhotoIsTakenFromAKnownKeyWithoutExif(t, Start)
}

func TestAHeldListingIsFoundOnceApprovedOnStrfry(t *testing.T) {
	aHeldListingIsFoundOnceApproved(t, Start)
}

func TestATakedownRemovesAListingEverywhereOnStrfry(t *testing.T) {
	aTakedownRemovesAListingEverywhere(t, Start)
}

func TestASellersDeletionRemovesEveryVersionOnStrfry(t *testing.T) {
	aSellersDeletionRemovesEveryVersion(t, Start)
}

func TestARestoreBringsBackNoRemovedListingOnStrfry(t *testing.T) {
	aRestoreBringsBackNoRemovedListing(t, Start)
}
