// Package atom imports test support outside its tests, and packages that only look like it.
package atom

import (
	_ "example.com/fixture/fakes"
	_ "example.com/fixture/misspelled"
	_ "example.com/fixture/nostr/nostrtest"
	_ "example.com/fixture/onlyintests"
	_ "example.com/fixture/plaintest"
	_ "example.com/fixture/testkit"
)
