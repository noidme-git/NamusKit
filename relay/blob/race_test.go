//go:build race

package blob_test

// readFactor is how many times over reading MaxBytes and one byte more readBudget lets Accept allocate. The race
// detector's build allocates each buffer io.ReadAll grows twice, as it does a PNG decoder's (measured: 1.27 MB where
// the plain build allocates 638 KB), so under it the factor is twice the plain build's. The budget stays a small
// multiple of MaxBytes, far below the 64 MiB a bomb holds.
const readFactor = 8
