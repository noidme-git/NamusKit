// Package atom imports test support outside its tests.
package atom

import (
	_ "example.com/fixture/contract/contracttest"
	_ "example.com/fixture/follow/followtest"
	_ "example.com/fixture/nostr/nostrtest"
	_ "example.com/fixture/policy/policytest"
	_ "example.com/fixture/testkit"
)
