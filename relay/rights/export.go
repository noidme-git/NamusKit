package rights

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"iter"
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/httpauth"
	"github.com/noidme-git/NamusKit/relay/nostr"
	"github.com/noidme-git/NamusKit/relay/strict"
)

// ExportPath is where a person asks for an export of what a relay's operator holds about their key: a GET they sign
// for its whole URL with the key (NIP-98). The links to exports are below it.
const ExportPath = "/rights/v1/export"

// ExportMaterial is the kind of material an export is kept under in the operator's sealed store: an Online kind,
// whose retention the instance's schedule gives as an export's life at least, so a link works as long as it says.
const ExportMaterial = "export"

// ReasonExport is the reason the case of a request for an export gives.
const ReasonExport = "rights.export"

// DefaultExportLife is how long an export's link works when Options gives no life: 7 days.
const DefaultExportLife = 7 * 24 * time.Hour

const (
	// exportPrefix begins the ID of each case a request for an export opens, the ID of the credential that asked
	// after it; an ID that begins "rights/" is this package's, which intake refuses from outside, as with
	// vanishPrefix.
	exportPrefix = "rights/export/"
	// credentialWindow is how far a credential's date may be from the time it's checked at, either way: NIP-98's
	// minute.
	credentialWindow = time.Minute
	// partBytes is the most one sealed part of an export holds: the most a NIP-44 version 2 payload seals.
	partBytes = 65535
)

// Link is where an export is downloaded from, and until when.
type Link struct {
	// Ticket is the ticket number of the export's case.
	Ticket cases.TicketNumber
	// Ref references the export in the sealed store.
	Ref cases.SealedRef
	// Expires is when the link stops working.
	Expires time.Time
}

// Path is the link's path, which Download takes: ExportPath, the ticket number and the reference, each after a
// slash.
func (l Link) Path() string {
	return ExportPath + "/" + l.Ticket.String() + "/" + string(l.Ref)
}

// Export makes an export of what the relay's operator holds about a key, for a request a credential (NIP-98) in
// header, the request's Authorization header, says the key made: a GET, request, checked at the time, a minute
// either way. It returns the link the export is downloaded from, which works for the export's life, 7 days unless
// Options gives another.
//
// An export is a JSON document, {"v", "key", "made", "cases", "labels", "bans", "registration"}, sealed (NIP-44) from
// the operator's key (the Mailbox's) to the key it's about. That key's holder opens it, and so does the operator's
// key, as NIP-44's conversation key is the same from either side; no other key does:
//
//   - cases: the cases about the key, one of its addresses, or an event or a blob the case store traced to it, in
//     the store's order, each with its ticket number, kind, subject, reason, class, state, due dates and trail;
//     never its raw ID, its reporter or its evidence, so no report shows who made it. An order an authority made is
//     left out, as the law may have the operator keep it from the person it's about.
//   - labels: the operator's labels (NIP-32) about the key.
//   - bans: the entries on the ban list on the tickets of the cases shown, and those of the key, its vanishing, its
//     addresses and its devices; but none on an order's ticket.
//   - registration: the devices the key came from, as the gate keys them, and when the relay first and last saw it.
//
// Every time in an export but when it was made is the day it falls on, as the second its midnight (UTC) is since
// 1970, so no time in it points to who made a report. The document is sealed in parts of at most 65535 bytes, the
// most a NIP-44 payload seals, each ending where a character does, so each is text, as NIP-44 seals; its holder opens
// them in order and joins them.
//
// A request is a data-rights case of the key's, for ReasonExport, which the export is the evidence of, decided once
// it's made. While a key's export lasts, Export answers each request for another with its link, and makes none.
//
// Each request whose credential passes writes for good: one from a key with no lasting export, even a key the relay
// never saw, opens a case in the case store and keeps an export in the sealed store; one while an export lasts reads
// it, a read the sealed store's index keeps. So the program that serves the route limits its requests per network.
//
// A credential that doesn't pass is ErrCredential, wrapping httpauth's or nostr's problem, and nothing is made. A case
// the store opened off the request's period, on a table Clocks didn't make, is ErrPeriod; the export is kept, and the
// next request gets its link. Any other error is the stores' or the mailbox's, and the request is to be made again.
func (r *Rights) Export(ctx context.Context, header string, request httpauth.Request) (Link, error) {
	now := r.now()
	credential, err := httpauth.Verify(header, request, httpauth.Window{Before: credentialWindow,
		After: credentialWindow}, now)
	if err != nil {
		return Link{}, fmt.Errorf("%w: %w", ErrCredential, err)
	}
	key := credential.PubKey
	r.lock.Lock()
	defer r.lock.Unlock()
	held, err := r.cases.About(ctx, key)
	if err != nil {
		return Link{}, err
	}
	if link, lasts, err := r.lastingExport(ctx, held, key, now); err != nil || lasts {
		return link, err
	}
	document, err := r.document(ctx, key, held, now)
	if err != nil {
		return Link{}, err
	}
	expires := time.Unix(now.Add(r.exportLife).Unix(), 0).UTC()
	kept, err := r.seal(ctx, document, key, expires)
	if err != nil {
		return Link{}, err
	}
	ref, err := r.material.Keep(ctx, ExportMaterial, kept)
	if err != nil {
		return Link{}, err
	}
	c, err := r.openRequest(ctx, cases.Case{ID: exportPrefix + credential.ID, Kind: cases.Rights,
		Subject: cases.Subject{Type: cases.SubjectKey, Value: key}, Reason: ReasonExport, Class: Class,
		Evidence: []cases.SealedRef{ref}})
	if err != nil {
		return Link{}, err
	}
	if err := r.decide(ctx, c); err != nil {
		return Link{}, err
	}
	return Link{Ticket: cases.TicketNumberOf(c.ID), Ref: ref, Expires: expires}, nil
}

// Download returns the export the path of a link (Link.Path) names, as it's served to whoever has the link, as JSON:
// {"v", "from", "expires", "parts"}, the key it's sealed from, when its link stops working, in seconds since 1970,
// and its sealed parts (NIP-44 version 2, in base64), in order. It serves nothing but an export: it returns
// ErrNoExport for a path that doesn't name the export of a request's case, as its evidence, or an export the
// sealed store no longer keeps; ErrExpired for one whose link has stopped working; ErrDamaged for one the sealed store
// keeps damaged, which the key's next request for an export replaces; and the stores' own errors.
//
// Each call whose path names an export reads it, whoever has the link, and the sealed store's index keeps the read
// for good; so the program that serves the route limits its requests per network, as Export's.
func (r *Rights) Download(ctx context.Context, path string) ([]byte, error) {
	number, ref, named := parseLink(path)
	if !named {
		return nil, ErrNoExport
	}
	c, found, err := r.cases.Find(ctx, number)
	if err != nil {
		return nil, err
	}
	if !found || !isExport(c) || c.Evidence[0] != ref {
		return nil, ErrNoExport
	}
	kept, expires, err := r.readExport(ctx, c)
	if err != nil {
		return nil, err
	}
	if !r.now().Before(expires) {
		return nil, ErrExpired
	}
	return kept, nil
}

// lastingExport is the link of key's newest export among the cases held, and whether it lasts at now. A stop that
// left its case undecided, it decides.
func (r *Rights) lastingExport(ctx context.Context, held []cases.Case, key string, now time.Time) (Link, bool,
	error) {
	var newest cases.Case
	for _, c := range held {
		if isExport(c) && c.Subject.Value == key && (newest.ID == "" || !c.Opened().Before(newest.Opened())) {
			newest = c
		}
	}
	if newest.ID == "" {
		return Link{}, false, nil
	}
	_, expires, err := r.readExport(ctx, newest)
	if err != nil || !now.Before(expires) {
		return Link{}, false, ignoreGone(err)
	}
	if err := r.decide(ctx, newest); err != nil {
		return Link{}, false, err
	}
	return Link{Ticket: cases.TicketNumberOf(newest.ID), Ref: newest.Evidence[0], Expires: expires}, true, nil
}

// isExport reports whether c is the case of a request for an export, which holds the export as its evidence.
func isExport(c cases.Case) bool {
	return c.Kind == cases.Rights && c.Reason == ReasonExport && strings.HasPrefix(c.ID, exportPrefix) &&
		c.Subject.Type == cases.SubjectKey && len(c.Evidence) == 1
}

// readExport reads the export c holds as its evidence, for c, and returns it as it's kept and when it expires;
// ErrNoExport when the sealed store no longer keeps it.
func (r *Rights) readExport(ctx context.Context, c cases.Case) ([]byte, time.Time, error) {
	kept, found, err := r.material.Read(ctx, c.Evidence[0], cases.TicketNumberOf(c.ID))
	switch {
	case err != nil:
		return nil, time.Time{}, err
	case !found:
		return nil, time.Time{}, ErrNoExport
	}
	var export sealedExport
	if err := strict.Decode(kept, &export); err != nil {
		return nil, time.Time{}, fmt.Errorf("%w: %w", ErrDamaged, err)
	}
	if export.V != 1 || export.Expires < 1 {
		return nil, time.Time{}, ErrDamaged
	}
	return kept, time.Unix(export.Expires, 0).UTC(), nil
}

// ignoreGone is err, or nil for ErrNoExport or ErrDamaged: an export the sealed store no longer keeps, or keeps
// damaged, doesn't last, so a new one is made.
func ignoreGone(err error) error {
	if errors.Is(err, ErrNoExport) || errors.Is(err, ErrDamaged) {
		return nil
	}
	return err
}

// decide moves c, the case of a request answered, on to decided, through acknowledged; unless it's decided or closed
// already.
func (r *Rights) decide(ctx context.Context, c cases.Case) error {
	c, err := r.acknowledge(ctx, c)
	if err != nil || c.State() == cases.Decided || c.State() == cases.Closed {
		return err
	}
	_, err = r.cases.Move(ctx, cases.TicketNumberOf(c.ID), cases.Decided)
	return err
}

// parseLink is the ticket number and the reference a link's path names, as Link.Path writes them, and whether it
// names them so.
func parseLink(path string) (cases.TicketNumber, cases.SealedRef, bool) {
	rest, below := strings.CutPrefix(path, ExportPath+"/")
	ticket, ref, cut := strings.Cut(rest, "/")
	if !below || !cut || !isPlainName(ref) {
		return cases.TicketNumber{}, "", false
	}
	number, err := cases.ParseTicketNumber(ticket)
	return number, cases.SealedRef(ref), err == nil
}

// sealedExport is an export as the sealed store keeps it and Download serves it.
type sealedExport struct {
	V       int      `json:"v"`
	From    string   `json:"from"`
	Expires int64    `json:"expires"`
	Parts   []string `json:"parts"`
}

// seal seals document from the operator's key to key, in parts of at most partBytes that are each text, and returns
// the export as it's kept, expiring at expires.
func (r *Rights) seal(ctx context.Context, document []byte, key string, expires time.Time) ([]byte, error) {
	export := sealedExport{V: 1, From: r.mailbox.PublicKey(), Expires: expires.Unix()}
	for part := range chunkText(document, partBytes) {
		payload, err := r.mailbox.Seal(ctx, part, key)
		if err != nil {
			return nil, err
		}
		export.Parts = append(export.Parts, payload)
	}
	return json.Marshal(export)
}

// chunkText is slices.Chunk for text, UTF-8: its parts, in order, of at most most bytes, each ending where a character
// does, so each is text on its own, as NIP-44 seals text. A part is cut short only by a character that would cross
// its end, so by 3 bytes at most. most is more than 3.
func chunkText(text []byte, most int) iter.Seq[[]byte] {
	return func(yield func([]byte) bool) {
		for rest := text; len(rest) > 0; {
			cut := min(len(rest), most)
			for back := 0; back < utf8.UTFMax-1 && cut < len(rest) && !utf8.RuneStart(rest[cut]); back++ {
				cut--
			}
			if !yield(rest[:cut:cut]) {
				return
			}
			rest = rest[cut:]
		}
	}
}

// document is what an export holds, before it's sealed.
type document struct {
	V            int               `json:"v"`
	Key          string            `json:"key"`
	Made         int64             `json:"made"`
	Cases        []shownCase       `json:"cases"`
	Labels       []nostr.Event     `json:"labels"`
	Bans         []shownBan        `json:"bans"`
	Registration shownRegistration `json:"registration"`
}

// shownCase is a case as an export shows it: no raw ID, no reporter, no evidence.
type shownCase struct {
	Ticket  string            `json:"ticket"`
	Kind    cases.Kind        `json:"kind"`
	Subject cases.SubjectType `json:"subject,omitempty"`
	Value   string            `json:"value,omitempty"`
	Reason  string            `json:"reason,omitempty"`
	Class   string            `json:"class,omitempty"`
	State   cases.State       `json:"state"`
	Due     shownDue          `json:"due,omitzero"`
	Trail   []shownStep       `json:"trail"`
}

// shownDue is a case's due dates as an export shows them.
type shownDue struct {
	Acknowledge int64 `json:"acknowledge,omitempty"`
	Resolve     int64 `json:"resolve,omitempty"`
}

// shownStep is a step of a case's trail as an export shows it.
type shownStep struct {
	State cases.State `json:"state"`
	At    int64       `json:"at"`
}

// shownBan is a ban list's entry as an export shows it.
type shownBan struct {
	Subject bans.Subject `json:"subject"`
	Value   string       `json:"value"`
	Lift    bool         `json:"lift,omitempty"`
	Why     string       `json:"why"`
	Ticket  string       `json:"ticket"`
	At      int64        `json:"at"`
	Until   int64        `json:"until,omitempty"`
}

// shownRegistration is what the relay registered of a key, as an export shows it.
type shownRegistration struct {
	Devices []string `json:"devices,omitempty"`
	First   int64    `json:"first,omitempty"`
	Last    int64    `json:"last,omitempty"`
}

// document is the export of what's held about key, the cases held among it, as of now, as JSON.
func (r *Rights) document(ctx context.Context, key string, held []cases.Case, now time.Time) ([]byte, error) {
	registration, err := r.registrations.About(ctx, key)
	if err != nil {
		return nil, err
	}
	labels, err := r.labels.About(ctx, key)
	if err != nil {
		return nil, err
	}
	export := document{V: 1, Key: key, Made: now.Unix(), Cases: []shownCase{}, Labels: labels,
		Bans: []shownBan{}, Registration: shownRegistration{Devices: registration.Devices,
			First: day(registration.First), Last: day(registration.Last)}}
	if export.Labels == nil {
		export.Labels = []nostr.Event{}
	}
	shown, withheld := map[string]bool{}, map[string]bool{}
	for _, c := range aboutKey(held, key) {
		ticket := cases.TicketNumberOf(c.ID).String()
		if c.Kind == cases.Order {
			withheld[ticket] = true
			continue
		}
		shown[ticket] = true
		export.Cases = append(export.Cases, showCase(c, ticket))
	}
	if list := r.bans(); list != nil {
		for _, entry := range list.Entries() {
			if !withheld[entry.Ticket] && (shown[entry.Ticket] || isAbout(entry, key, registration.Devices)) {
				export.Bans = append(export.Bans, shownBan{Subject: entry.Subject, Value: entry.Value,
					Lift: entry.Lift, Why: entry.Why, Ticket: entry.Ticket, At: day(entry.At), Until: day(entry.Until)})
			}
		}
	}
	return json.Marshal(export)
}

// showCase is c, numbered ticket, as an export shows it.
func showCase(c cases.Case, ticket string) shownCase {
	shown := shownCase{Ticket: ticket, Kind: c.Kind, Subject: c.Subject.Type, Value: c.Subject.Value,
		Reason: c.Reason, Class: c.Class, State: c.State(), Trail: []shownStep{},
		Due: shownDue{Acknowledge: day(c.Due.Acknowledge), Resolve: day(c.Due.Resolve)}}
	for _, step := range c.Trail {
		shown.Trail = append(shown.Trail, shownStep{State: step.State, At: day(step.At)})
	}
	return shown
}

// isAbout reports whether entry bans key, its vanishing, one of its addresses, or one of devices, the key's.
func isAbout(entry bans.Entry, key string, devices []string) bool {
	switch entry.Subject {
	case bans.Key, bans.Vanished:
		return entry.Value == key
	case bans.Address:
		address, err := nostr.ParseAddress(entry.Value)
		return err == nil && address.PubKey == key
	case bans.Device:
		return slices.Contains(devices, entry.Value)
	}
	return false
}

// day is the day t falls on, as the second its midnight (UTC) is since 1970; 0 for the zero time.
func day(t time.Time) int64 {
	if t.IsZero() {
		return 0
	}
	return t.UTC().Truncate(24 * time.Hour).Unix()
}
