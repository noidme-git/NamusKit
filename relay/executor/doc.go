// Package executor carries out a relay's moderators' decisions: it runs the plans package plans makes, step by
// step, on the services each step acts on, and records when each step starts and when it ends, so a plan a crash
// stopped goes on from where it was, and the times stay on record:
//
//	e, err := executor.Open(executor.Options{Dir: stateDir, Name: "runs", Targets: targets})
//	go func() { resumed <- e.Resume(ctx) }() // as the program starts: what a stop left part way, beside new plans
//	err = e.Run(ctx, plan)                    // a decision's plan, to its last step or one that fails for good
//	err = e.RunBy(ctx, plan, "staff:7f3a")    // one a member of staff ordered, whose move is theirs
//	times, err := e.Times(ticket)             // when each step of the case's runs started, and was done or failed
//
// # Runs
//
// Run journals the plan, as Plan.MarshalJSON writes it, then runs its steps in order, each once the one before it has
// succeeded, and journals when each step starts, before its first try, and when it's done. A step that fails runs
// again after a wait that grows, by Options' Backoff on Options' clock, until it succeeds or the run's context ends, so
// a service that's down holds up only the runs that need it; a failure trying again can't mend ends the run instead
// (see Failures). The journal is one of package journal's files, in a folder the program owns: a run's first record
// holds its plan, and each record after names a step started, done or failed, with the time it was, so the journal
// says which step each run goes on from. Every step is idempotent: run again, it leaves what it left once. So when a
// program stops between a step and its record, the step runs again when the run goes on, and changes nothing more;
// it keeps the time it first started at. Open reads the journal back, its plans through plans.ParsePlan, and Resume
// runs every run the journal holds that hasn't finished; one stopped by its context, by a record the disk refused, or
// by a clock that gave a time a record can't hold, waits in the journal for it too.
//
// RunBy runs a plan a member of staff ordered, as Run does, but for them: its first record names them, and its move,
// the decision, is theirs in the case journal, after a stop too. A run Run gives, such as an automatic hold's or a
// data-rights request's, moves its case as the executor's own (Actor).
//
// Times reads back a case's runs, each step with when it started and when it was done or failed, by Options.Now in
// whole seconds, as the case journal keeps its times: the operator's record of each step. The proof of when a
// decision was carried out, which the case's clocks are held to, is the case journal's move, which a plan makes last,
// once every other step is done, and which the case journal's hash chain and signed checkpoints keep.
//
// A run is a case's: its plan names the case's ticket. A case has one run at a time, so its plans never interleave:
// Run refuses a plan for a case whose last plan hasn't finished (ErrBusy), until Resume finishes that one or it fails.
// A plan is made from where its case stood, so Run also refuses, before any step, one whose move the case can't make
// from where it stands by then (ErrStale), as when someone else decided it meanwhile: of two decisions made on a case
// at once, one runs, the one the case journal records, and the other does nothing. Runs of different cases are
// independent, and Resume runs them side by side, so one that waits doesn't hold up the rest. A run may wait long, for
// a service that's down, so a program runs Resume beside the Runs of its new plans, as the example does, never before
// them. The journal keeps every run, finished, failed or not: what a decision did stays on record beside the case.
//
// # Failures
//
// A target answers a failure that trying again can't mend with an error that wraps ErrFinal: an approval's event the
// hold store no longer holds, as one that lapsed at its expiry or that a newer version replaced; a move the case's
// states don't allow, as for a case closed while its plan ran, or of a case the case journal no longer has; an event
// strfry can't take as one line, and a filter it won't delete by; and an eviction of one value too long for a control
// line. An import whose events the relay's store still doesn't hold after Options.ImportTries tries fails so too, as
// when the store holds an event's deletion. Such a failure ends the run there: the executor logs it, journals the step
// failed, with its time, runs none of the steps after it, and Run, or Resume, returns the failure. The case may then
// take another plan, as one that releases the events an approval couldn't import.
//
// # Targets
//
// Each kind of step acts on the services its Targets give it:
//
//   - delete-events and import act on the relay's own store: Strfry runs strfry's own commands beside the relay,
//     each a subprocess with fixed arguments and never a shell, a filter one argument of NIP-01's JSON and an
//     event's bytes its input, unchanged. It never deletes by a filter that names no event, author or tag value,
//     which would take every author's events.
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
//     the case journal records, is when the decision was carried out, the proof the case's clock reads; by the member
//     of staff who ordered the run (RunBy), or by Actor. A move to where the case stands already is done.
//   - seal, forget, label, unlabel, notify-author and notify-reporter act on what the operator's wiring makes, such
//     as the evidence store and the mailbox, through the Runner it gives for each kind, which it tells when the step
//     first started, so what the runner dates by it, such as a notice, is the same on each try.
//
// Run refuses a plan with a step whose target it wasn't given (ErrNoTarget), and Open refuses a journal holding an
// unfinished run with such a step, before anything runs, so a run never stops part way for want of one.
//
// It logs what it recovers from, through Options.Log: what package journal recovers from, each step that fails and
// is tried again, and each that fails for good. A line names a run by its number and a step by its place and kind,
// never what the plan names.
//
// Level: organism.
package executor
