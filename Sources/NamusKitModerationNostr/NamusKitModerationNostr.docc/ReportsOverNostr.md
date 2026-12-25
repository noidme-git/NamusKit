# Reports over Nostr

How a report travels from a person's device to the operator over Nostr relays, who learns what on the way, how the
operator's word on it comes back, and what the person's relays learn from their block list.

## Overview

NamusKitModeration's `ReportDesk` keeps the person's tickets and sends each report through its service.
``NostrReportService`` is that service on Nostr: it turns one report into a NIP-56 report (kind 1984), sends it as its
``NostrReportService/Delivery`` says, and gives the ticket's update in `sent` once the relays it needs hold it. When it
says to try later, the desk sends the report again; the service keeps no tickets of its own.

### What a report holds

The report names its subject as Nostr does, and people by the keys the app's `PersonKeys` gives:

| Subject | Its tags |
|---|---|
| A person | `["p", key, category]` |
| An item | `["a", address, category]`, then its author's `p` |
| A message | `["e", id, category]`, then its author's `p` |
| A photo or video | `["x", sha256, category]`, then what holds it when that's known, `["a", address, category]` for an item or `["e", id, category]` for an event, then `["server", url]` when the subject says where it's kept, then its owner's `p` |

The category is NIP-56's, as the reason's "nip56" extra in the operator's catalogue names it, and "other" when it names
none. The person's details are the event's content. After the subject come `["reason", id]`, `["report", id]`,
`["on-behalf", "true"]` when the person reports for someone else, `["contact", text]` when they gave one, a
`["link", url]` for each link, and an `["evidence", kind, …]` for each piece of evidence. The event is dated when the
person made the report, so the operator works out the same record digest the device did. A subject the report can't
name so, such as a person the app knows no key for, is refused before anything is sent.

The package's `relay-vectors` folder holds cases of the reports the service sends, in `report-rumors.json`, and of the
operator's word on tickets, in `ticket-updates.json`, for an operator's server to check its own code against.

### Two ways to send it

| | ``NostrReportService/Delivery/privately(to:relay:)``, recommended | ``NostrReportService/Delivery/publicly`` |
|---|---|---|
| Who reads the report | the operator alone | anyone |
| Who learns which key filed it | the operator alone | everyone |
| Where it goes | the operator's relay alone, which must take it | every relay of the pool; one taking it is enough |
| Its date | the report's; the outer layers' are set back at random, up to two days by default | the report's |
| Proof of work | on every report's wrap | only when a relay asks |
| A contact or evidence | goes to the operator | refused before anything is made |

Privately, the report is a rumor: the event unsigned, so it proves nothing if it leaks. The reporter's signer seals it
(kind 13) to the report key and signs the seal, and the seal is gift-wrapped (NIP-59, kind 1059) under a key made for
that wrap alone, which names only the report key. The operator's relay sees a wrap to the report key, its size, when
it came and the connection it came on, and nothing of who filed it or what about. The report key opens the wrap and the
seal, and the seal's signature tells the operator which key filed it. The report goes out on the pool's connection to
the operator's relay and no other, so give the service a pool that holds that relay.

Publicly, the report is an event anyone can read, signed by the reporter, for other Nostr clients. It isn't the
default, because everyone sees who reported whom. A contact and evidence are for the operator alone, so a public report
that carries either is refused before any key is made.

### Anonymous reports

A reason the operator's catalogue marks `isAnonymous` has its reports sealed, or signed when they go publicly, by a
one-time key instead of the reporter's, and so does a report marked `isAnonymous`, as NamusKitModeration's `ReportDesk`
marks each report it files under an anonymous reason. Each ticket has its own key, made for it and never a person's,
kept in the secret store the service is given, such as the keychain. A report filed again, as after a lost answer, is
sealed by the same key, so the operator takes it as the same report without learning who filed it. A report filed
anonymously, or a ticket sealed so once, stays so, whatever a later catalogue says: the catalogue is the operator's,
whom the key hides the reporter from, so neither a new copy before the report first goes nor a relay that has it sent
again ties it to the reporter. While the keys can't be read or kept, as before the device's first unlock, no report is
sent, rather than one that might go under the person's key.

The one-time key hides the person's key, and no more:

- An anonymous report may carry no contact, which would say who filed it: it's refused.
- Its details, links and evidence go as the person gave them, and may say who they are.
- The relay knows the connection the report came on. Give the service a pool whose relay presents none of the person's
  keys when it asks for a login (NIP-42), and, when the relay mustn't learn the device's network address either, a
  connector on a private network route, such as NamusKitTor's.

The operator's word on an anonymous ticket is written to the ticket's one-time key. Following the messages to those
keys waits for the app's chat over Nostr and isn't built yet, so for now the device doesn't hear the operator on an
anonymous ticket. The step ``NostrReportService/register(into:)`` adds to the app's data wipe removes the one-time keys,
so nothing on the device ties the person to what they reported anonymously, and with them the means to open the
operator's word on those tickets.

### The report key and its rotation

``NostrReportService/Delivery/privately(to:relay:)`` takes the report key the app pins. The operator's signed catalogue
may announce another in a `["report-key", hex]` tag, and that one then takes the pinned key's place. Each
``NostrReportService/file(_:)`` loads the catalogue through the ``CatalogueSource`` and wraps the report to the key that
same read's copy announces, so the reasons a report is checked against and the key it goes to come from one signed copy,
whatever other loads, or a data wipe, do meanwhile. It keeps the pinned key when the copy announces none, when its tag
holds no valid key, or when the load found no valid copy.

So the operator rotates the report key without an app release: it signs a new copy of the catalogue that announces the
new key. Wraps to the old key still come for a while, those already on its relay and those from a device that read an
older copy, such as one that reached no relay and read the copy it kept: keep the old key able to open them until none
can arrive. Only a copy one of the operator's pinned keys signed counts, so no relay can send reports to a key of its
own; anyone holding an operator key could, so those keys need the same care as the report key.

### Proof of work

A relay that takes writes from anyone may ask for proof of work (NIP-13), so that sending costs something. The
service's NamusKitNostr `ProofOfWork`, 8 bits tried for 2 seconds by default, is both the work done on each private
report and the most done on any report:

- Privately, the wrap is mined, the one event the relay sees, under its own key before that key signs it. The rumor
  and the seal carry no work. When time runs out, mining settles for a lower target, and the wrap commits only what it
  met.
- Publicly, a report is mined only when a relay asks.

A relay that answers `pow:` and asks for no more than the proof of work's target has the report made again once, mined
to what it asks: a new wrap, with a new key and date, or the public event mined and signed again. When a relay asks
again, the desk tries later. A relay that asks for more, or any `pow:` answer to a service given no proof
of work, refuses the report. Mining is timed on the clock the service is given.

### When a relay doesn't take it

A relay's answer means what NamusKitNostr's `PublishVerdict` says. Accepted, `duplicate:` among it, gives the ticket's
update in `sent`. A report the relays take no more of for now gives `ModerationError.rateLimited(retryAfter:)`, as the
pool reads their answers together, its `PublishResult.rateLimit`: `rate-limited:` with the wait the relay asks for, or a
relay whose writes the pool has paused, as after such an answer, with the time left on the pause; of several relays a
public report goes to, any one of which may take it, the shortest wait. A relay that fails, doesn't answer or answers
`error:` gives `ModerationError.unavailable`, and so does a report that waits only for a relay the pool rests after it
failed: the desk sends the report again later. A private report's
wrap that a relay finds too old is wrapped again once, with a new date; a public report keeps the date the person made
it, so a relay that takes only recent events refuses it. Any other refusal gives `ModerationError.refused`, and the
ticket fails.

### The operator's word on a ticket

The operator answers on a ticket with a private chat message (NIP-17, kind 14) from one of its keys, gift-wrapped to
the key the report was sealed by: the person's, or the ticket's one-time key. Its text is for the person, in their
language, and any chat client shows it as a direct message from the operator. Its tags carry the `ReportTicket.Update`
a desk applies, which ``TicketUpdateCoding`` reads and writes:

| Tag | Holds | When |
|---|---|---|
| `p` | the key the message is to | always |
| `ticket` | the ticket's number, such as `R-7K2M-9QXD-4HTA` | always |
| `state` | the ticket's state: `acknowledged`, `decided`, `appealed`, `closed` and the others of `ReportTicket.State` | always |
| `due` | the date the operator promises to decide by | when it promises one |
| `digest` | its SHA-256 of the report as it recorded it, in lowercase hex | when it gives one |
| `outcome` | the decision's outcome: `approved`, `removed`, `dismissed` and the others of `ModerationDecision.Outcome` | for a decision |
| `decided` | when it was decided; the message's date when there's no tag | for a decision |
| `automated` | `true`, when no person decided | for a decision |
| `reason` | a reason's identifier and title, then its details when it has some | for each reason of a decision |
| `appeal` | the appeal's state: `open`, `pending`, `upheld` or `overturned`; open when there's no tag | for a decision's appeal |
| `appeal-until` | the last date to appeal | for a decision's appeal |
| `appeal-route` | a link to the body to go to next | for a decision's appeal |

Dates are whole seconds since 1970, in decimal digits alone, and an update is dated as the message: the rumor's own
date, not its wrap's. ``TicketUpdateCoding/update(from:author:)`` takes a message only from a key the app pinned, and
only when that key sealed it, as the gift wrap's opening proves. It skips tags it doesn't know, so an operator may add
its own, but a tag it knows that doesn't read, such as a date with a sign or a digest in capitals, makes the whole
message no update, so a damaged one is never applied in part. A message that isn't an update stays a conversation with
the operator.

The app receives these messages as it receives any direct message: this kit doesn't follow the person's messages.
Give each update to the desk's `receive(_:)` as it comes. The desk applies them in the order of their dates, so one
that arrives before the update it follows waits for it. ``TicketUpdateCoding/rumor(for:from:to:text:)`` writes the
same message, as an operator sends it.

Appeals don't travel over Nostr yet: ``NostrReportService/appeal(_:statement:)`` throws
`ModerationError.unavailable` until the app's chat over Nostr carries them. A decision's `appeal-route` names where the
person may go next.

### The block list on the relays

A ``NostrBlockListStore`` keeps the person's block list in their mute list (NIP-51, kind 10000), so their other devices,
and other Nostr apps, block what they block. The list is signed by the person's key, and their relays may serve it to
anyone. Its ``NostrBlockListStore/Privacy`` decides where a new item goes:

- ``NostrBlockListStore/Privacy/private``, the default: sealed (NIP-44) from the person's key to itself, so only they
  read it. The relays still see that the list exists, when it changes, and roughly how many items it holds, from the
  sealed part's length.
- ``NostrBlockListStore/Privacy/public``: in the event's tags, for any app to read. Everyone, the people blocked among
  them, sees who and what the person blocks.

Only what a mute list names goes to the relays: people by their keys, words, topics and notes. A person the app knows
no key for, and a subject that isn't a Nostr event, such as a listing, stay on the device. The store changes only the
items it names, and an item already in the list stays where it is, public or private: a change of privacy applies to
what's blocked from then on, and what another app put in the list stays as it was.

Private items another app sealed in a form the kit can't open, such as NIP-04's, are never written over unnoticed.
While the newest list holds some, ``NostrBlockListStore/holdsUnreadableItems`` is true and the store holds the device's
changes back, until the person agrees those items go and the app calls ``NostrBlockListStore/discardUnreadableItems()``.

A save never writes over a version of the list the store hasn't read, so it waits on the device:

- For every relay's copy. The store asks each relay of the pool, and writes only once every one has sent its copy or
  closed the request, however long that takes, one the pool's health rests among them: it sets no time limit, so a
  relay that can't be reached keeps the person's changes on the device until it answers, or until the app removes it
  from the pool. The list then goes to the relays that sent their copy, never to one that closed the request: a relay
  the app removes from the pool closes the request, and one the pool rests as the list goes out, after it failed
  writes, is passed over while another of them takes it, and gets the list with a later save.
- For the newest version to open. When the person's signer can't open it now, as when a signer kept elsewhere doesn't
  answer in time, the store asks again with the next save, or when the relays send a version; meanwhile
  ``NostrBlockListStore/holdsUnreadableItems`` stays false, as nothing is known to be unreadable.
- When every relay closes the request, the store stops following the list, and keeps saves on the device until the app
  loads the store again.

Each list sent is built on the newest version: the snapshot saved is merged with the change that version came in as,
item by item, as the block list merges it, so what the version added stays and what it removed stays out, unless the
snapshot changed that item later. A snapshot the block list took before it merged a newer version, as when it saved
while that version came in, never undoes what the version did.

The device keeps the list, and the relays' copy it last saw, in files in the store's directory. A data wipe removes
them and leaves the mute list on the relays: it's the person's, shared with their other devices and apps.
