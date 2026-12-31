// Package storetest gives tests a fake store, which only tests run.
//
// Level: organism.
// Test support.
package storetest

// Store is a fake store.
type Store struct {
	kept map[string]string
}
