package rights

import (
	"context"
	"fmt"
	"sync"
	"time"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/contract"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/plans"
)

// RegistrationRecord is the kind of material a vanishing keeps a key's registration record under in the operator's
// sealed store: an Offline kind, sealed to the evidence key the operator keeps off the server, which the instance's
// schedule names with how long the law keeps such records, as it names every kind the store keeps.
const RegistrationRecord = "registration"

// ReasonVanish is the reason the case of a request to vanish gives: its plan's ban of the vanished key names it, on
// the case's ticket.
const ReasonVanish = "rights.vanish"

// Cases is the operator's case store (package casejournal), as rights opens its cases in it and reads them, through
// an adapter the program writes, which makes each change as the actor "system:rights".
type Cases interface {
	// Open opens c, a case not yet opened (cases.Open), at the store's time, on the store's clocks, and returns it
	// as opened. It opens nothing, and returns an error, when another case holds c's ticket number. The store's
	// clocks are a table Clocks made, so a request's case is due when its period ends. Every case this package opens
	// has an ID under cases.RightsIDPrefix, which the store opens no case from outside under, as intake refuses a
	// report's (cases.IsReservedID), so no one takes a request's ticket number first.
	Open(ctx context.Context, c cases.Case) (cases.Case, error)
	// Find returns the case numbered n, and whether there's one.
	Find(ctx context.Context, n cases.TicketNumber) (cases.Case, bool, error)
	// Move moves the case numbered n to the state to, at the store's time, and returns it as it then stands.
	Move(ctx context.Context, n cases.TicketNumber, to cases.State) (cases.Case, error)
	// About returns every case the store traces to key among its owners, as the case journal's Query by Owner
	// finds them: those about the key or one of its addresses, and those about an event or a blob the program traced
	// to it.
	About(ctx context.Context, key string) ([]cases.Case, error)
}

// Executor runs a plan (package plans) to its end: the operator's executor, which journals the plan and each step it
// runs, so a plan a stop cut short goes on from where it was.
type Executor interface {
	// Run runs plan, every step in order, and returns once its last step has run, or with the error that stopped
	// it. Of a plan whose move its case can't make by then, as one decided meanwhile, it runs nothing, and returns an
	// error that wraps cases.NotAMove.
	Run(ctx context.Context, plan plans.Plan) error
}

// Material is the operator's sealed store (package sealed), as rights keeps registration records and exports in it,
// through an adapter the program writes, which keeps and reads as the actor "system:rights".
type Material interface {
	// Keep keeps data as material of kind, sealed, for the kind's retention, and returns its reference.
	Keep(ctx context.Context, kind string, data []byte) (cases.SealedRef, error)
	// Read returns the Online material ref references, read for the case numbered about, which the store's index
	// names as the read's reason, and whether the store keeps it: false for a reference to nothing, or to material
	// shredded.
	Read(ctx context.Context, ref cases.SealedRef, about cases.TicketNumber) ([]byte, bool, error)
}

// Registrations says what a relay registered of a key: the devices it came from, as the gate keys them, and when the
// relay first and last saw it, as its write policy and its gate record them.
type Registrations interface {
	// About returns what the relay registered of key; the zero Registration for a key it never saw.
	About(ctx context.Context, key string) (Registration, error)
}

// Registration is what a relay registered of a key.
type Registration struct {
	// Devices are the devices the key came from, each as 64 lowercase hex digits of the keyed hash bans.DeviceValue
	// makes of its ID, never the ID.
	Devices []string
	// First is when the relay first saw the key; the zero time for never.
	First time.Time
	// Last is when the relay last saw the key; the zero time for never.
	Last time.Time
}

// Labels gives the public labels (NIP-32) an operator published about a key.
type Labels interface {
	// About returns the operator's label events, kind 1985, about key: on the key itself, its events and its
	// addresses, as the relay holds them, each as nostr.ParseEvent reads one, so its text is UTF-8, as an export's is.
	About(ctx context.Context, key string) ([]nostr.Event, error)
}

// Holdings says what the operator's stores hold for a case beyond what its subject names, through an adapter the
// program writes: what a vanishing would otherwise take from a case it keeps, which its plan seals for the case first
// (plans.KeptCase). Each answer names events by ID and blobs by SHA-256, as 64 lowercase hex digits, never their
// contents.
type Holdings interface {
	// Held returns key's events that the write policy's hold store holds for c, held while c is looked at, as its
	// hold put them there (package holds): the hold store keeps their only copy, which a vanishing of key makes the
	// policy forget.
	Held(ctx context.Context, c cases.Case, key string) ([]string, error)
	// Blobs returns the blobs the case store traces to c, as it keeps a case's traces (package casejournal): such as
	// the photos its subject's events name.
	Blobs(ctx context.Context, c cases.Case) ([]string, error)
	// Owned returns the blobs key owns on the blob server, as its records list an owner's (package bloblife): a
	// vanishing of key ends its ownership of each, and a blob goes once no key owns it.
	Owned(ctx context.Context, key string) ([]string, error)
}

// Options are what a Rights works with. Each is required, but ExportLife.
type Options struct {
	// Instance is what a vanishing's plan needs of the instance: the links its relay answers at, one of which a
	// request to vanish must name, unless it names every relay, and the modules it runs beside its relay.
	Instance plans.Instance
	// Cases opens the data-rights cases, and finds the cases about a key.
	Cases Cases
	// Executor runs a vanishing's plan.
	Executor Executor
	// Material keeps registration records and exports, sealed.
	Material Material
	// Registrations says what the relay registered of a key.
	Registrations Registrations
	// Labels gives the operator's labels about a key.
	Labels Labels
	// Holdings says what the operator's stores hold for each case a vanishing keeps, beyond what its subject names.
	Holdings Holdings
	// Bans gives the ban list as it stands, as package banfile's reader keeps it.
	Bans func() *bans.List
	// Mailbox is the operator's mailbox (contract.Mailbox), which seals each export from the operator's key to
	// the key it's about.
	Mailbox contract.Mailbox
	// Now is the time.
	Now func() time.Time
	// ExportLife is how long an export's link works; zero for DefaultExportLife.
	ExportLife time.Duration
}

// Rights answers what people ask of a relay's operator about their keys' data. Several goroutines may use it at
// once.
type Rights struct {
	instance      plans.Instance
	cases         Cases
	executor      Executor
	material      Material
	registrations Registrations
	labels        Labels
	holdings      Holdings
	bans          func() *bans.List
	mailbox       contract.Mailbox
	now           func() time.Time
	exportLife    time.Duration
	// lock is held while a request's case is found or opened, and while an export is made, so a request opens one
	// case, and a key has one export at a time.
	lock sync.Mutex
}

// New makes a Rights. It returns ErrOptions for options that leave one out or give an export's life below none.
func New(o Options) (*Rights, error) {
	refused := ""
	switch {
	case o.Cases == nil:
		refused = "no case store"
	case o.Executor == nil:
		refused = "no executor"
	case o.Material == nil:
		refused = "no sealed store"
	case o.Registrations == nil:
		refused = "no registrations"
	case o.Labels == nil:
		refused = "no labels"
	case o.Holdings == nil:
		refused = "no holdings"
	case o.Bans == nil:
		refused = "no ban list"
	case o.Mailbox == nil:
		refused = "no mailbox"
	case o.Now == nil:
		refused = "no clock"
	case o.ExportLife < 0:
		refused = "an export's life below none"
	}
	if refused != "" {
		return nil, fmt.Errorf("%w: %s", ErrOptions, refused)
	}
	life := o.ExportLife
	if life == 0 {
		life = DefaultExportLife
	}
	return &Rights{instance: o.Instance, cases: o.Cases, executor: o.Executor, material: o.Material,
		registrations: o.Registrations, labels: o.Labels, holdings: o.Holdings, bans: o.Bans, mailbox: o.Mailbox,
		now: o.Now, exportLife: life}, nil
}

// openRequest opens c, the case of a data-rights request, in the case store, and returns it as opened: due to be
// resolved when its period ends, LongestPeriod after it opened at the latest. A case the store opened due later, or
// never, as on a table Clocks didn't make, stays opened, and openRequest returns ErrPeriod; the request taken again
// finds it and goes on, so a store set up wrong stops no request for good.
func (r *Rights) openRequest(ctx context.Context, c cases.Case) (cases.Case, error) {
	opened, err := r.cases.Open(ctx, c)
	if err != nil {
		return cases.Case{}, err
	}
	if due := opened.Due.Resolve; due.IsZero() || due.After(opened.Opened().Add(LongestPeriod)) {
		return cases.Case{}, ErrPeriod
	}
	return opened, nil
}

// acknowledge moves c to acknowledged while it's received, as a case moves on from received to nowhere else, and
// returns it as it then stands.
func (r *Rights) acknowledge(ctx context.Context, c cases.Case) (cases.Case, error) {
	if c.State() != cases.Received {
		return c, nil
	}
	return r.cases.Move(ctx, cases.TicketNumberOf(c.ID), cases.Acknowledged)
}
