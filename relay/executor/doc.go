// Package executor carries out a relay's moderators' decisions: it runs the plans package plans makes, step by
// step, on the services each step acts on, and records each step once it's done, so a plan a crash stopped goes on
// from where it was:
//
//	e, err := executor.Open(executor.Options{Dir: stateDir, Name: "runs", Targets: targets})
//	err = e.Resume(ctx)          // as the program starts: finish what a stop left part way
//	err = e.Run(ctx, plan)       // a decision's plan, to its last step
//
// # Runs
//
// Run journals the plan, as Plan.MarshalJSON writes it, then runs its steps in order, each once the one before it
// has succeeded, and journals each step as it's done. The journal is one of package journal's files, in a folder the
// program owns: a run's first record holds its plan, and each record after names the step done, so the journal says
// which step each run goes on from. Every step is idempotent: run again, it leaves what it left once. So when a
// program stops between a step and its record, the step runs again when the run goes on, and changes nothing more.
// Open reads the journal back, its plans through plans.ParsePlan, and Resume runs every run the journal holds that
// hasn't finished; one stopped by its context, or by a record the disk refused, waits in the journal for it too.
//
// A run is a case's: its plan names the case's ticket. A case has one run at a time, so its plans never interleave:
// Run refuses a plan for a case whose last plan hasn't finished (ErrBusy), until Resume finishes that one. Runs of
// different cases are independent, and Resume runs them side by side, so one that waits doesn't hold up the rest.
// The journal keeps every run, finished or not: what a decision did stays on record beside the case.
//
// # Targets
//
// Each kind of step acts on one service, its target, which the program gives in Targets. A delete-events step goes
// to the relay's own store, a filter at a time: Strfry runs strfry's own commands beside the relay, each a
// subprocess with fixed arguments and never a shell, the filter one argument of NIP-01's JSON. Deny and undeny
// append bans, and lifts of them, to the ban list's file, through package banfile's writer, which the policy, the
// gate, the blob server and search read; each entry gives the plan's reason and ticket. The blob server takes
// delete-blobs and search takes evict, each through its control socket (package control), and an eviction too long
// for one control line goes in parts; the cache in front of the blob server takes purge-cache. A move goes through
// the case journal (package casejournal): a plan moves its case last, so the move's time, which the case journal
// records, is when the decision was carried out, the proof the case's clock reads. A move to where the case stands
// already is done. The steps of kinds whose target the operator's wiring makes, such as sealing evidence and telling
// an author, go to the Runner it gives for their kind.
//
// Run refuses a plan with a step whose target it wasn't given (ErrNoTarget), and Open refuses a journal holding an
// unfinished run with such a step, before anything runs, so a run never stops part way for want of one.
//
// It logs what it recovers from, through Options.Log: what package journal recovers from, and each step that fails
// and is tried again. A line names a run by its number and a step by its place and kind, never what the plan names.
//
// Level: organism.
package executor
