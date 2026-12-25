// Package plans says, step by step, what a relay's moderators' decisions do, as values an executor runs. A planner
// takes a decision on a case (package cases), with what the operator's tools found of its subject, and gives a Plan:
// the case's ticket, the decision's reason, and its steps, in order.
//
//   - Takedown removes what a case is about: an event and every version at its address, an address, every event by a
//     key, or a blob, with the photos no other live event names and those the case's hold quarantined.
//   - Vanish honours a request to vanish (NIP-62) that names the relay, keeping what open cases and orders hold.
//   - Hold holds a case's live events out of sight while it's looked at, quarantining the photos they name when
//     asked, and Approval puts held events back, byte for byte as their author signed them, and lifts the
//     quarantine; each undoes the other.
//
// For example:
//
//	plan, err := plans.Takedown{Case: decided, Author: author, Photos: photos}.Plan(instance)
//	data, err := json.Marshal(plan) // the executor journals the plan, then runs each step
//
// Every step is of one of the kinds Kinds lists, and gives only the fields its kind takes (see Step). Each is
// idempotent, so an executor that stops part way runs again the step it was running, and each step runs once the one
// before it has succeeded. A plan's bans come first, so a copy of what it removes, sent again by anyone who kept one,
// is refused while the rest runs; and its last step moves the case, held or decided, so the move's time is when the
// decision was carried out, the proof the case's clock reads. A plan never closes a case: a decision can still be
// appealed.
//
// A plan is made for an Instance: the modules it runs beside its relay and its moderation worker, the links its relay
// answers at, and how it labels in public. A step for a module the instance doesn't run is left out, so it's skipped,
// not failed: an instance with no search has nothing to evict. So are a seal's blobs on an instance with no blob
// server, which alone keeps a blob's bytes. A hold and an approval refuse an instance with no hold store instead,
// where the hold's deletion would lose the events.
//
// A plan names what it acts on by reference, events by ID, addresses, keys, blobs by hash and links, never by their
// contents, so a journal of plans holds no one's posts. Its public labels say only removed, held or warning, in the
// operator's namespace, and never why: a decision's reason travels only in its private notices.
//
// Its JSON is read and written strictly, through package strict: ParsePlan and ParseStep refuse every value that
// breaks a rule, each at its path, and a plan or a step they'd refuse isn't written, so an executor reads back the
// plan it journaled.
//
// It works on values only: no I/O, no logging, and no clock; the time comes in as a value.
//
// Level: atom.
package plans
