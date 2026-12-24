//go:build !race

package blob_test

// readFactor is how many times over reading MaxBytes and one byte more readBudget lets Accept allocate: io.ReadAll
// grows its buffer in steps and then copies what it read into one slice. race_test.go doubles it for the race
// detector's build.
const readFactor = 4
