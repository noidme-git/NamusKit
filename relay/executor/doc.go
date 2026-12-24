// Package executor carries out a relay's moderators' decisions: it runs the plans package plans makes, step by
// step, on the services each step acts on, and records when each step starts and when it's done, so a plan a crash
// stopped goes on from where it was, and the times stay on record:
//
//	e, err := executor.Open(executor.Options{Dir: stateDir, Name: "runs", Targets: targets})
//	err = e.Resume(ctx)           // as the program starts: finish what a stop left part way
//	err = e.Run(ctx, plan)        // a decision's plan, to its last step
//	times, err := e.Times(ticket) // when each step of the case's runs started and was done
//
// # Runs
//
// Run journals the plan, as Plan.MarshalJSON writes it, then runs its steps in order, each once the one before it has
// succeeded, and journals when each step starts, before its first try, and when it's done. A step that fails runs
// again after a wait that grows, by Options' Backoff on Options' clock, until it succeeds or the run's context ends, so
// a service that's down holds up only the runs that need it. The journal is one of package journal's files, in a
// folder the program owns: a run's first record holds its plan, and each record after names a step started or done,
// with the time it was, so the journal says which step each run goes on from. Every step is idempotent: run again, it
// leaves what it left once. So when a program stops between a step and its record, the step runs again when the run
// goes on, and changes nothing more; it keeps the time it first started at. Open reads the journal back, its plans
// through plans.ParsePlan, and Resume runs every run the journal holds that hasn't finished; one stopped by its
// context, by a record the disk refused, or by a clock that gave a time a record can't hold, waits in the journal for
// it too.
//
// Times reads back a case's runs, each step with when it started and when it was done, by Options.Now in whole
// seconds, as the case journal keeps its times: the proof, step by step, of when a decision was carried out, which the
// case's clocks are held to, beside the case journal's time of the move that ends it.
//
// A run is a case's: its plan names the case's ticket. A case has one run at a time, so its plans never interleave:
// Run refuses a plan for a case whose last plan hasn't finished (ErrBusy), until Resume finishes that one. Runs of
// different cases are independent, and Resume runs them side by side, so one that waits doesn't hold up the rest.
// The journal keeps every run, finished or not: what a decision did stays on record beside the case.
//
// # Targets
//
// Each kind of step acts on the services its Targets give it:
//
//   - delete-events and import act on the relay's own store: Strfry runs strfry's own commands beside the relay,
//     each a subprocess with fixed arguments and never a shell, a filter one argument of NIP-01's JSON and an
//     event's bytes its input, unchanged.
//   - hold, import and release act on the write policy's hold store. A hold copies events from the relay's store,
//     as a Reader gives them, into the hold store. An import, an approval's, gives the relay each event byte for
//     byte as the hold store keeps it, once the hold store has approved it, so the policy lets it through, and reads
//     it back before the step is done, so the release after it never drops an event the relay doesn't hold.
//   - deny and undeny append bans, and lifts of them, to the ban list's file through package banfile's writer,
//     which the policy, the gate, the blob server and search read; each entry gives the plan's reason and ticket.
//   - delete-blobs acts on the blob server and evict on search, each through its control socket (package control),
//     and an eviction too long for one control line goes in parts; purge-cache acts on the cache in front of the
//     blob server.
//   - move acts on the case journal (package casejournal): a plan moves its case last, so the move's time, which
//     the case journal records, is when the decision was carried out, the proof the case's clock reads. A move to
//     where the case stands already is done.
//   - seal, forget, label, unlabel, notify-author and notify-reporter act on what the operator's wiring makes, such
//     as the evidence store and the mailbox, through the Runner it gives for each kind.
//
// Run refuses a plan with a step whose target it wasn't given (ErrNoTarget), and Open refuses a journal holding an
// unfinished run with such a step, before anything runs, so a run never stops part way for want of one.
//
// It logs what it recovers from, through Options.Log: what package journal recovers from, and each step that fails
// and is tried again. A line names a run by its number and a step by its place and kind, never what the plan names.
//
// Level: organism.
package executor
