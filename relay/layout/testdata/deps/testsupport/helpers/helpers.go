// Package helpers imports testing outside its tests, as test support does, without the line.
//
// Level: organism.
package helpers

import "testing"

// Helper marks a function a test helper.
func Helper(t testing.TB) { t.Helper() }
