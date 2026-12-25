package main

// problem is a refusal of the worker's own: of its configuration, its profile or its keys. It names the rule, never a
// value.
type problem string

// Error renders the refusal.
func (p problem) Error() string { return string(p) }

// failure is a failure of the worker's own work, in fixed words: it names what failed, never a value, so a line may
// carry it as it is.
type failure string

// Error renders the failure.
func (f failure) Error() string { return string(f) }
