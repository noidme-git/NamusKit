// Package plans says, step by step, what a relay's moderators' decisions do, as values its executor runs: a Plan is
// a case's ticket, its reason, and its steps, in order, each one of the kinds Kinds lists, with the fields its kind
// takes. Its JSON is read and written strictly, through package strict, so an executor that journals a plan before
// running it reads back the plan it wrote.
//
// It works on values only: no I/O, no logging, and no clock; the time comes in as a value.
//
// Level: atom.
package plans
