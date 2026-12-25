package plans

import (
	"slices"

	"github.com/noidme-git/NamusKit/relay/bans"
	"github.com/noidme-git/NamusKit/relay/cases"
	"github.com/noidme-git/NamusKit/relay/nostr"
)

// Takedown is a decision to take down what a case is about, with what the operator's tools found of it before
// planning: who made it, its address, the photos its events name, and what of it the hold store holds.
type Takedown struct {
	// Case is the case decided: its subject is what goes, its reason is why, its ID gives the ticket, and its
	// reporter, when it left a way to reach them, is told.
	Case cases.Case
	// Author is the key of whoever made the subject, as 64 lowercase hex digits, when it's known: they're told, and
	// banned when BanAuthor says so. An address's author and a key are their own; given, it must be theirs.
	Author string
	// Address is an event subject's address, when its kind is replaceable or addressable: every version there goes,
	// and is banned, with the event. Only an event subject takes one.
	Address string
	// Photos are the blobs the subject's events name, with their links; for a blob subject, the blob itself, which
	// goes whatever else names it, and the photos its hold quarantined. A photo goes when no live event the takedown
	// leaves names it; one the case's hold quarantined goes whatever else names it, as material the case judged, so
	// the hold's ban of its hash ends in its removal, never in a lift: a takedown lifts no ban, so it ends no other
	// case's.
	Photos []Photo
	// Held are the subject's events, by ID, that the hold store holds, held while the case was looked at: since the
	// hold store keeps their only copy, they're sealed for the case, then released, and their held label withdrawn.
	Held []string
	// BanAuthor bans the author's key too, for a case that's repeated or serious.
	BanAuthor bool
}

// Photo is a blob a subject's events name. A hold and an approval read only its hash and links; its flags are what
// the operator's tools found of it for a takedown.
type Photo struct {
	// Hash is its SHA-256, as 64 lowercase hex digits.
	Hash string
	// URLs are the links it's served at, which a purge removes from the cache: one or more for a photo that goes, on
	// an instance with a cache.
	URLs []string
	// NamedElsewhere says a live event the takedown doesn't remove names it too, so it stays: it isn't sealed,
	// banned, deleted, purged or evicted. A blob subject's own photo goes whatever names it, and so does a
	// quarantined one.
	NamedElsewhere bool
	// Quarantined says the case's hold quarantined the photo (Hold.Photos), so its hash is banned for the case.
	Quarantined bool
}

// targets are what a step acts on, by the fields that name them.
type targets struct {
	events, addresses, keys, blobs []string
}

// Plan is the takedown's plan on the instance in. Its steps, in order, leaving out those for a module the instance
// doesn't run, and a seal's blobs on one with no blob server:
//
//  1. deny: ban the event's ID and its address, or the address, the key or the blob, then the hashes of the photos
//     that go, and the author's key when BanAuthor asks; first, so a copy sent again is refused while the rest runs;
//  2. seal: copy what goes into the evidence store, for the case, with the held events the release drops;
//  3. delete-events: delete the event and every version at its address, or the address's, or every event by the key;
//  4. release: drop the subject's held events from the hold store;
//  5. delete-blobs: delete the photos that go (see Photos), or the blob;
//  6. purge-cache: purge their links;
//  7. evict: evict from search what goes;
//  8. unlabel: withdraw the held label from the held events, when the instance labels holds;
//  9. label: label what goes removed, when the instance labels at all (a blob takes no label);
//  10. notify-author and notify-reporter: tell the author, when known, and the reporter, when the case has one, that
//     it was removed;
//  11. move: the case is decided, which is the proof its clock reads. It isn't closed: the decision can be appealed.
//
// It refuses, with an Error, a case with no ID, no subject or a reason the ban list can't write; an author or an
// address that isn't the subject's; a ban of an author who isn't known; a photo given twice, or a blob's takedown
// naming another blob its hold didn't quarantine; a photo that goes with no link, on an instance with a cache, which
// would go on serving it (ErrNoLink); and a value of the wrong shape.
func (t Takedown) Plan(in Instance) (Plan, error) {
	plan, err := planFor(t.Case, in)
	if err != nil {
		return Plan{}, err
	}
	what, author, err := t.resolve()
	if err != nil {
		return Plan{}, err
	}
	removed, err := t.RemovedPhotos()
	if err != nil {
		return Plan{}, err
	}
	if t.BanAuthor && author == "" {
		return Plan{}, ErrNoAuthor
	}
	if in.runs(ModuleCache) && slices.ContainsFunc(removed, func(photo Photo) bool { return len(photo.URLs) == 0 }) {
		return Plan{}, ErrNoLink
	}
	if slices.ContainsFunc(t.Held, func(id string) bool { return !isHex64(id) }) {
		return Plan{}, ErrValue
	}
	var hashes, links []string
	for _, photo := range removed {
		hashes = append(hashes, photo.Hash)
		links = append(links, photo.URLs...)
	}
	gone := what
	gone.blobs = hashes
	sealed := gone
	sealed.events = union(what.events, t.Held)
	denied := what.bans()
	for _, hash := range hashes {
		denied = append(denied, Ban{Type: bans.Hash, Value: hash})
	}
	if t.BanAuthor && t.Case.Subject.Type != cases.SubjectKey {
		denied = append(denied, Ban{Type: bans.Key, Value: author})
	}
	steps := []Step{{Kind: KindDeny, Bans: denied}, sealed.step(Step{Kind: KindSeal, Ticket: plan.Ticket})}
	if !what.isEmpty() {
		steps = append(steps, what.step(Step{Kind: KindDeleteEvents}))
	}
	if len(t.Held) > 0 {
		steps = append(steps, Step{Kind: KindRelease, Events: t.Held})
	}
	if len(hashes) > 0 {
		steps = append(steps, Step{Kind: KindDeleteBlobs, Blobs: hashes})
	}
	if len(links) > 0 {
		steps = append(steps, Step{Kind: KindPurgeCache, URLs: links})
	}
	steps = append(steps, gone.step(Step{Kind: KindEvict}))
	if in.Labels.Holds && len(t.Held) > 0 {
		steps = append(steps, Step{Kind: KindUnlabel, Label: LabelHeld, Namespace: in.Labels.Namespace,
			Events: t.Held})
	}
	if in.labels() && !what.isEmpty() {
		steps = append(steps, what.step(Step{Kind: KindLabel, Label: LabelRemoved,
			Namespace: in.Labels.Namespace}))
	}
	steps = append(steps, notices(t.Case, author, OutcomeRemoved)...)
	return finished(plan, in, append(steps, Step{Kind: KindMove, To: cases.Decided}))
}

// resolve is what the subject's events are, as the steps that remove them name them, and its author's key, or ""
// when it isn't known.
func (t Takedown) resolve() (targets, string, error) {
	subject := t.Case.Subject
	if t.Address != "" && subject.Type != cases.SubjectEvent {
		return targets{}, "", ErrAddress
	}
	if t.Author != "" && !isHex64(t.Author) {
		return targets{}, "", ErrAuthor
	}
	switch subject.Type {
	case cases.SubjectEvent:
		if !isHex64(subject.Value) {
			return targets{}, "", ErrSubject
		}
		what := targets{events: []string{subject.Value}}
		if t.Address == "" {
			return what, t.Author, nil
		}
		address, err := nostr.ParseAddress(t.Address)
		if err != nil || !isAddress(t.Address) {
			return targets{}, "", ErrAddress
		}
		what.addresses = []string{t.Address}
		author, err := sameAuthor(t.Author, address.PubKey)
		return what, author, err
	case cases.SubjectAddress:
		address, err := nostr.ParseAddress(subject.Value)
		if err != nil || !isAddress(subject.Value) {
			return targets{}, "", ErrSubject
		}
		author, err := sameAuthor(t.Author, address.PubKey)
		return targets{addresses: []string{subject.Value}}, author, err
	case cases.SubjectKey:
		if !isHex64(subject.Value) {
			return targets{}, "", ErrSubject
		}
		author, err := sameAuthor(t.Author, subject.Value)
		return targets{keys: []string{subject.Value}}, author, err
	case cases.SubjectBlob:
		if !isHex64(subject.Value) {
			return targets{}, "", ErrSubject
		}
		return targets{}, t.Author, nil
	}
	return targets{}, "", ErrSubject
}

// RemovedPhotos are the photos the takedown removes, in the order Photos gives them, after a blob subject's own:
// those no other live event names, those the case's hold quarantined, and a blob subject's own, whatever names them.
// It refuses a photo whose hash or one of whose links isn't one (ErrValue), a photo given twice, and a blob's
// takedown naming another blob its hold didn't quarantine (ErrPhoto), as Plan does.
func (t Takedown) RemovedPhotos() ([]Photo, error) {
	if err := checkPhotos(t.Photos); err != nil {
		return nil, err
	}
	if blob := t.Case.Subject; blob.Type == cases.SubjectBlob {
		removed := []Photo{{Hash: blob.Value}}
		for _, photo := range t.Photos {
			switch {
			case photo.Hash == blob.Value:
				removed[0].URLs = photo.URLs
			case photo.Quarantined:
				removed = append(removed, photo)
			default:
				return nil, ErrPhoto
			}
		}
		return removed, nil
	}
	var removed []Photo
	for _, photo := range t.Photos {
		if !photo.NamedElsewhere || photo.Quarantined {
			removed = append(removed, photo)
		}
	}
	return removed, nil
}

// checkPhotos refuses a photo whose hash or one of whose links isn't one (ErrValue), and a photo given twice
// (ErrPhoto).
func checkPhotos(photos []Photo) error {
	var seen []string
	for _, photo := range photos {
		if !isHex64(photo.Hash) || slices.ContainsFunc(photo.URLs, func(link string) bool { return !isLink(link) }) {
			return ErrValue
		}
		if slices.Contains(seen, photo.Hash) {
			return ErrPhoto
		}
		seen = append(seen, photo.Hash)
	}
	return nil
}

// sameAuthor is the subject's author, given is the author the caller gave, or "" for none; ErrAuthor when they
// differ.
func sameAuthor(given, subjects string) (string, error) {
	if given != "" && given != subjects {
		return "", ErrAuthor
	}
	return subjects, nil
}

// isEmpty reports whether the targets name nothing.
func (t targets) isEmpty() bool {
	return len(t.events)+len(t.addresses)+len(t.keys)+len(t.blobs) == 0
}

// step is template with the targets set in the fields that name them.
func (t targets) step(template Step) Step {
	template.Events, template.Addresses, template.Keys, template.Blobs = t.events, t.addresses, t.keys, t.blobs
	return template
}

// bans are the bans of what the targets' events are: each event, address and key.
func (t targets) bans() []Ban {
	var banned []Ban
	for _, id := range t.events {
		banned = append(banned, Ban{Type: bans.Event, Value: id})
	}
	for _, address := range t.addresses {
		banned = append(banned, Ban{Type: bans.Address, Value: address})
	}
	for _, key := range t.keys {
		banned = append(banned, Ban{Type: bans.Key, Value: key})
	}
	return banned
}
