# NamusKit

A family of small, composable Swift kits for building apps on Apple platforms.

Each kit is its own library product in one Swift package, so an app links only what it uses: a design system,
API clients, identities and encryption, realtime connections, messaging, media, calls and more. An app becomes a thin
composition of kits plus its own settings and brand.

> **Status:** 0.x. Every kit has the same version, from 0.1.0. Until 1.0 a minor version may remove public API that an
> earlier one deprecated, as [CONTRIBUTING.md](CONTRIBUTING.md#public-api-and-versions) says, and the three kits marked
> as a draft below may change in any way.

## Requirements

- iOS 26 or later, macOS 26 or later
- Swift 6.4 (Xcode 27)

## Installation

Add the package in Xcode (File > Add Package Dependencies) or in `Package.swift`:

```swift
.package(url: "https://github.com/noidme-git/NamusKit.git", from: "0.1.0")
```

`from:` takes every version up to 1.0, and while the version is 0.x a minor version may remove API an earlier one
deprecated. To take only the patch versions of the minor version you chose, and move to the next when you're ready,
ask for up to the next minor version instead (in Xcode, the Up to Next Minor Version rule):

```swift
.package(url: "https://github.com/noidme-git/NamusKit.git", .upToNextMinor(from: "0.1.0"))
```

Then add the kits you need to your target, for example `NamusKitUI` and `NamusKitAPI`. [CHANGELOG.md](CHANGELOG.md)
says what each version changes.

## Documentation

- **Website:** [noidme-git.github.io/NamusKit](https://noidme-git.github.io/NamusKit/), with the DocC documentation
  of the kits and a [component gallery](https://noidme-git.github.io/NamusKit/gallery/) showing every NamusKitUI
  component in each built-in theme, light and dark, as built from the commit its landing page names.
- **Build it yourself:** [CONTRIBUTING.md](CONTRIBUTING.md#build-the-documentation-website).

## The kits

The full map of the kits, their layers and the rules they follow are in [docs/KITS.md](docs/KITS.md).

Kits ready on `main`, except the three marked as a draft, which are on hold and may change in any way:

- **NamusKitCore** (Base): a log with private-by-default messages, log sinks and JSON Lines export, an identifier
  redactor, secret stores (keychain and in-memory), key-value stores (`UserDefaults` and in-memory), file stores
  (on disk and in memory), a registry other kits add entries to, a resumable data wipe, a stopwatch that reads an
  injected clock as the time since a start, work held to a time limit on that clock and waits that grow between tries,
  and `PersonID`, how every kit names a person: by the app's own text for them, never shown.
- **NamusKitWire** (Base): byte formats: a byte writer and reader for fixed-width integers, LEB128 varints and
  length-prefixed fields, length-prefixed framing with an incremental frame decoder, TLV records, versioned
  envelopes, a strict JSON parser and canonical JSON encoder, and base64url and hex. Every decoder throws a typed
  `WireError` on bad input and never traps.
- **NamusKitIdentity** (Identity): keys and identities on CryptoKit: an identity is an Ed25519 signing key and an
  X25519 agreement key kept together; its public identity carries the verifying key, the agreement key and a
  fingerprint. Seal to an identity with the sender's signature, seal anonymously with HPKE, agree a shared key for
  each direction, seal with ChaCha20-Poly1305, and seal any secret with a passphrase (scrypt and XChaCha20-Poly1305).
  Public values have raw, base64url text and `Codable` forms, and an identity `KeyRing` keeps identities in a Core
  secret store, rotates them without losing the old keys and joins Core's data wipe.
- **NamusKitLanguage** (Identity, draft): a small, strict JSON format for an app's screens, with no SwiftUI of its own:
  an app manifest, screens, fragments, themes, data, settings and words in a String Catalog, checked against the
  vocabulary the kits and the app register (components, capabilities, data providers, native screens and types) and
  loaded only from the app's own bundle under a lockfile of SHA-256 digests, so nothing from the network can add a
  screen, a formula or an action; a release build checks as release whatever the app asks. Typed formulas that can't
  loop, stay within a step budget and fail closed; content decoded as its declared type, its text keeping what writing
  needs (tabs, line breaks, the joiners and direction marks of scripts and emoji) and nothing that hides or reorders
  it; signed remote settings bound to one app, a sequence and an expiry at most thirty days ahead by default (verified
  with the Identity kit's key); request and link URLs built from declared endpoints only; and sensitive values
  followed wherever they go, with what they choose and what a capability reading the location, contacts, camera or
  microphone returns sensitive too. Every problem has a permanent code, the declared names nearest a misspelt one and,
  in a formula, the place it breaks; a project check for build tools writes the lock. The format's reference, examples
  and JSON Schemas are in [docs/namus](docs/namus/SPEC.md). The log holds counts, codes, type names and durations,
  never a value or an identifier.
- **NamusKitAPI** (Network): an HTTP client built on `URLSession`: typed endpoints with safe request paths and
  JSON, form or custom bodies, middleware for authorization and request signing, retry policies with backoff,
  jitter and `Retry-After`, a per-client write budget (a token bucket with reserves by priority), network routes
  that can switch to a private path between attempts, and typed `APIError`s that log through Core.
- **NamusKitRealtime** (Network): WebSocket connections that stay up: they reconnect under the API kit's retry
  policies, wait for a network instead of spending attempts, check the socket with pings, authenticate every new
  socket, and move to a new network by opening the new socket before closing the old one, writing again any message
  whose write failed. Its state is a value and a stream, and a scripted server and network monitor drive it in tests
  with an injected clock.
- **NamusKitNostr** (Network): the Nostr protocol: private and public keys with their hex and NIP-19 forms, events
  that are always checked (SHA-256 IDs and BIP-340 Schnorr signatures on secp256k1), filters and subscriptions,
  relays on the Realtime kit's connections that restore subscriptions on every new socket and answer NIP-42
  challenges (what a relay refused for want of credentials is sent again once it accepts a key, within one
  deadline), relay pools that publish to the relays you choose and merge subscriptions, typed publish outcomes with
  the relay's reason for a refusal, NIP-44 encryption and NIP-59 gift wraps for private messages, addressable
  events' addresses, NIP-09 deletions and NIP-62 requests to vanish, NIP-51 lists with private items sealed to the
  owner's own key, a signer seam that signs and seals, and a Blossom client over the API kit that keeps blobs such as
  photos under their SHA-256, asks whether a server keeps one, asks before it uploads, has another server copy one
  (BUD-04), checks what it fetches against its address, and signs a short kind-24242 authorization for each upload,
  copy and deletion.
- **NamusKitMesh** (Network): a Bluetooth LE mesh: nearby devices link in both roles at once, announce their public
  identity from the Identity kit with a little data of the app's own, and relay packets for each other until a hop
  limit runs out, so a message reaches devices out of range of its sender. Announces and messages are signed and
  count only once checked; peer IDs change on a timer and anyone can check them; a peer is a neighbour only once it
  signs a challenge on its link; packets longer than a link's datagrams are split and joined; each link has its own
  write queue (announces, then the device's own messages, then relays); and peers, seen packets and waiting relays
  are bounded and shared fairly between links, so a flooding device can't take all the room. An in-memory radio
  simulates many devices in tests. It doesn't keep, acknowledge or encrypt messages: pair it with an outbox and seal
  private payloads to their recipient.
- **NamusKitSync** (Network): an outbox that sends each item once over transports tried in order, retries with
  backoff until one accepts it, follows delivery and read receipts through typed delivery states, sends urgent items
  first, picks up after a relaunch from a Core file store, and a filter that drops items received twice.
- **NamusKitTor** (Network): a private route through Tor for the API kit's clients and the Realtime kit's sockets,
  with no Tor code of its own: a Tor library built separately plugs in through a small engine seam, and a client
  starts it, follows its bootstrap under a policy (a timeout, restarts with backoff) and reports its state as a value
  and a stream. Its route waits while Tor starts and fails rather than go directly while Tor can't carry traffic; a
  ready-made wiring starts and stops Tor as the app's private switch changes. An in-memory client stands in for tests.
- **NamusKitRTC** (Network): WebRTC for calls behind a seam, with no WebRTC code of its own: the app adapts the WebRTC
  build it links to a small peer-connection engine. An ICE policy picks the STUN servers (a TURN relay is off by
  default), a session signals the device's own addresses first (IPv6 before IPv4) and gathers for a ringing call only
  when it's a contact's, quality tiers set Opus's bitrate and packet time down to 6 kbps voice for weak links and
  negotiate decoder extensions a peer without them ignores, ICE restarts never drop a pair being checked or just
  selected, and the audio session and a statistics report are read as values. An in-memory engine runs whole calls
  in tests on the Mac.
- **NamusKitAI** (Domain): on-device generative AI through Apple's Foundation Models: model availability,
  sessions with streamed and structured responses, tools, prompt templates that keep values apart from
  instructions, typed errors that never carry prompt or response text, and a scripted model for tests.
- **NamusKitNotifications** (Domain): local notifications on `UserNotifications`: content, triggers, categories and
  actions as values; a notifier that asks permission, schedules, replaces and removes notifications, sets the badge and
  turns taps, actions and text replies into events or per-category handlers; a mute list for threads and for people,
  each for 8 hours, a week, always or a length of the app's own, with a policy for what a mute holds back; push
  registration that uploads the device token only when it changes and joins Core's data wipe; a push content rewriter
  for notification service extensions; and an in-memory scheduler for tests.
- **NamusKitContacts** (Domain): contacts keyed by the fingerprint of their public identity, with their profile, a
  nickname and whether their keys are verified; requests to become contacts, signed by the sender and sealed to the
  recipient, that the app delivers over any transport and each of which is applied once, turned away from anyone the
  app's block list blocks; signed invites with an expiration date, shared as a link or a QR code; safety numbers both
  people can compare; names from others cleaned before an app shows them; and everything kept in the app's own file
  store.
- **NamusKitSearch** (Domain): an on-device full-text index on the system's SQLite and FTS5, kept in a file store
  of the app's own: documents with a kind, a container, a title, a body, hidden keywords and a date; text searched as
  a person types it, word starts in any order or quoted phrases, with case, accents and keyboard spellings of Indic
  scripts, digits and emoji ignored, and scripts without spaces found anywhere; results ranked by BM25 or newest
  first, filtered and paged, with titles and snippets highlighted; and a step for Core's data wipe.
- **NamusKitGroups** (Domain): groups with members and admins that every member's device agrees on without a server:
  signed membership changes applied in one order on every device, rules for what admins may do, a key per epoch that
  rotates whenever membership changes and is sealed to each member, messages sealed and signed with the epoch's key,
  deliveries the app sends over any transport, invitations held until accepted, and history and keys kept in the
  app's own file and secret stores.
- **NamusKitPurchases** (Domain): in-app purchases through StoreKit 2 with no server: products, purchases and
  offers, subscriptions with their renewal state and grace periods, and the person's entitlements taken from the
  device's signed record. Only purchases whose signature verified grant anything; each reaches the app as an event
  (purchased or revoked) before it's finished; and a marketplace seam puts the App Store in the app and an in-memory
  marketplace in tests and previews.
- **NamusKitMedia** (Domain): photos, videos and voice notes, with no interface: photos decoded within limits,
  turned upright, stripped of metadata and written as JPEG or HEIC within a byte limit, with a thumbnail and a small
  placeholder; videos transcoded to MP4 in standard-range colour with poster frames; mono AAC settings and waveforms
  for voice notes; a compact binary descriptor of each item for the receiver; and large files moved in chunks whose
  SHA-256 is checked, in any order, resuming after a restart. Long work reports progress and can be cancelled
  without leaving a partial file.
- **NamusKitCalls** (Domain): calls without their media or signalling, which stay outside the kit: a call center that
  moves each call through its states (ringing, connecting, connected, reconnecting, on hold, ended with a reason), ends
  rings and connections that run out of time on an injected clock, and holds, ends or turns away a second call by the
  app's call waiting rule; the system's call screen through CallKit, or the app's own screens where there's none; a
  media engine seam, filled by NamusKitCallsRTC or by the app, started and stopped in order with the system's audio
  session; a history of every call that ends, kept from launch in a file the app's data wipe removes; and VoIP pushes
  through PushKit, each reported as a call at once, with the push token handed to the Notifications kit's push
  registration.
- **NamusKitCallsRTC** (Domain): the Calls kit's media engine over the RTC kit's peer sessions, so neither of those
  kits knows the other and an app that only wants the WebRTC helpers never links the calling glue: one peer session
  for each call, made as it rings or starts, that makes its offer or answer and carries its mute, hold, video and
  audio, with what the sessions signal handed to the app's signalling in the order the other side must take it; and a
  reporter that tells the call center when each call's media connects and drops. The log carries calls only redacted.
- **NamusKitMessaging** (Domain): conversations and their messages: one conversation per person (keyed by their
  fingerprint) or per group, whatever transport carried them, or, for an app that files by subject, one with a person
  about each thing they talk about; a group's members read from the group's own membership; messages named by their
  conversation, author and ID, each able to carry a part the app defines, such as an offer's step, with its text as
  the fallback; an SQLite history on the device with pages by each message's place in history, unread counts,
  retention counted from arrival and streams of changes; edits, deletions and reactions; a messenger that seals each
  message to every participant through the Sync outbox, opens and checks what arrives, asks the app's sender policy
  whether to accept, hold or refuse it, drops copies, and merges delivery and read receipts so a message's state
  never goes back.
- **NamusKitPlaces** (Domain): location on Core Location, as coarse as the app allows: a locator that asks for
  permission and gives back a recent location rounded to a district, a neighbourhood or exact; a live share that runs
  for a set time, paces its updates by distance and time with a heartbeat, and hands each numbered, versioned update
  to a sender the app provides, never a network of its own; geofences the system watches across relaunches, each
  crossing told once after its debounce; geohash cells that encode, decode, find neighbours and cover a region; and
  distances rounded honestly for display. A scripted source stands in for the device in tests, and the log never
  carries a coordinate, a geohash or an accuracy.
- **NamusKitPlacesNostr** (Domain): the Places kit's area posts over Nostr relays, for any feed tied to a place,
  such as notices for a neighbourhood, things lost and found, or listings: a feed writes only its own body, through
  a codec, and the kit writes the rest of the event and checks it when it reads one back: the scope's chain of
  geohash cells, one `g` tag for each, coarsest first, so a reader who asks at any of their lengths finds the post,
  and an event whose cells aren't one chain refused; topics as `t` tags, labels as NIP-32 `l` tags under the app's
  namespace, a replaceable post's `d` and a NIP-40 expiry. The filters that read an area for a query are split so
  none holds more values than the relay publishes, people map to keys through the Nostr kit's `PersonKeys`, and a
  feed signs with one signer, or with one the app derives for each cell, so its posts in different cells aren't
  linked by their key.
- **NamusKitSafety** (Domain): personal safety, with no contacts and no network of its own: an SOS that counts down
  for a few seconds the person can cancel, then alerts the people the app chose with where they are (from the Places
  kit's locator), follows with newer locations and ends with an all-clear; check-ins on a plan (once, every few hours
  or at set times) whose missed ones, after a grace period, alert the same people, with snooze and an all-clear on the
  next check-in, and a scheduler seam that hands each missed check-in to the app's server ahead of time; and safety
  reminders through the Notifications kit's notifier, with "I'm safe" and "Snooze" actions on the prompts. Each alert
  goes to each recipient in order through a sender the app provides, retried with a growing wait under a retry
  policy; every step shows in an incident for a screen to show; an ongoing SOS, an open missed check-in and alerts on
  their way carry on after a relaunch from a Core file store; and the log never carries a place, a name, a text or a
  check-in's time.
- **NamusKitListings** (Domain): listings for any marketplace, such as things for sale, homes to rent, jobs and
  services, with no interface, no words and no backend of its own: a listing with its price (once or per period, one
  amount or a range, open to offers or not), photos, locality, placements and the moderators' decisions, and the moves
  that take it through its life (in review, live, paused, closed, expired, rejected, removed) under a lifecycle the
  app can change, with expiry applied as time passes and a paid placement always marking it as an ad; categories from
  the backend, checked as one tree, whose schemas ask for attributes of every kind (text, numbers in their units,
  money, choices from listed or loaded options, flags and days) under conditions and check a listing against them,
  each problem typed and in a fixed order; and offers that go back and forth between buyer and seller under the
  marketplace's rules for turns, rounds, open offers and an answer window; allowances and packages, with a ledger
  that says which allowance a listing or a placement would use before the person tries; saved listings, and saved
  searches to hear of new matches; and a listing's reference that a conversation carries as a typed part. It reaches
  the marketplace only through `ListingService`, a seam neutral of any backend, and ships an in-memory adapter for
  tests and previews. `ListingCenter` keeps the person's listings, drafts, offers, saved listings, saved searches and
  allowances on the device across launches and offline: it sends each change once through an outbox, uploads photos
  as they're added, ends offers, listings and paid placements on time, and checks saved searches for new matches when
  the app refreshes in the background. Identifiers are checked where they come in, and people are Core's
  `PersonID`s.
- **NamusKitListingsNostr** (Domain): the Listings kit's service seam over Nostr relays, with photos on Blossom
  hosts, composed from the generic parts: the Listings kit's area listing service over the PlacesNostr kit's area
  posts, with the MediaNostr kit's photo host and a codec that writes a listing as an addressable event its owner
  signs (NIP-99's classified listing by default, the kind the app's choice), checked against the relay's published
  limits before it's signed, carrying its price and period, its status, a NIP-40 expiry, its category's path, its
  price's bands in the marketplace's currency and its place's geohash cells from length 3 to 6. The app's relay's
  answer decides each change: `duplicate:` means it's done, `rate-limited:` is a retry and `restricted:` a listing
  held for review or refused; once the relay has a listing, it's copied to the public relays the app names. A sale
  publishes the listing as sold until its sold lifetime ends; a deletion (NIP-09) reaches the app's relay and every
  relay recorded as holding it, those the app has since dropped included. Searches ask for the cells that cover an
  area and match the rest on the phone, the app's moderators' labels (NIP-32) become the listing's decisions, and
  saved listings are the person's private bookmark list (NIP-51).
- **NamusKitModeration** (Domain): reporting and moderation for any app, with no backend and no screens of its own,
  and apart from NamusKitSafety's SOS and check-ins: what a person reports (a person, an item, a message or a photo
  or video, with who made it and where it sits); the report itself, with the reason the operator lists, the person's
  own words, their answers and evidence, bounded so a report can't grow past what a server takes; the ticket it
  becomes, whose number (R-XXXX-XXXX-XXXX) the phone works out from the report before sending and the operator works
  out the same, read back whatever the case and with the letters people mistake for digits; the operator's decision,
  with its outcome, reasons and the appeal it offers; the operator's catalogue of reasons, checked as untrusted input
  and listed for each kind of subject, with its response clocks; content labels and warnings; a deny list that
  hides a subject by itself, its owner or where it sits; and a text screen that finds long numbers in any script or
  spelled out, links, email addresses, listed words, checked ID or card numbers and reserved names, each at its
  range in the text as given, from one strict document a server reads too. A person's words and identifiers never
  reach the log.
- **NamusKitModerationNostr** (Domain): the Moderation kit over Nostr relays: the operator's report catalogue, read
  from the document its pinned keys sign (NIP-78) in the person's language, checked as untrusted input, kept for when
  no relay answers, with the app's own as the fallback, and the report key it announces; and the operator's labels
  (NIP-32) on what's on screen, taken only from its pinned keys, in its namespace and its coarse words, with every
  removal kept in a deny list that hides cached copies and survives a relaunch.
- **NamusKitMediaNostr** (Domain): the Media kit's photo host seam on Blossom servers, through the Nostr kit's Blossom
  client: a photo and its thumbnail published only once stripped of all metadata, each file hashed and sent, after
  asking whether the server would take it, even to a server that keeps it already, so it's the signer's to take down,
  with a kind-24242 authorization the app's signer signs for that one file; the server's answer checked against the
  bytes, copies kept on more servers when the app asks, a takedown from every server, and the servers' answers mapped
  onto the Media kit's host errors, with a rate limit's wait. The servers, the number of copies and the signer are the
  app's, and the log carries sizes and outcomes, never a hash, an address or a server.
- **NamusKitTrust** (Domain): how far to trust a person, with no backend and no screens of its own, and apart from
  NamusKitSafety's SOS and check-ins: verification marks that say what an issuer checked about a person (a phone
  number, an email address, an identity document, a business, a photo, a purchase, or a kind of the issuer's own), in
  the issuer's words and never as a claim that someone is genuine, with when each stops holding; the signals the
  app's sources know of a person (when they were first seen, their marks, how far they are through contacts and how
  many contacts they share), merged across sources; and a policy that weighs them into where the person stands (the
  person using the app, an operator, someone known, someone checked, or a stranger), with the marks that count, from
  the issuers the app trusts and while they hold, and whether the account is new. A graph of who knows whom gives the
  distance and the shared contacts, and the app hands in what it knows through a source seam, so the kit imports no
  contacts kit.
- **NamusKitUI** (Design): a SwiftUI design system: six switchable theme families (glass, solid, elevated, outlined,
  immersive, high contrast) worked out from a brand (or palettes drawn by hand) whose text reads at WCAG AA on every
  surface, in light and dark and with Increase Contrast; surfaces by role, corners, borders, elevation, density,
  motion and haptics from the theme, which applies the accessibility settings once for every view; and accessible
  components: avatar, badge, chip, icon and buttons; a conversation's marks (bubble shape, delivery ticks, typing
  dots, waveform, verification badge, swipe stamp) and marks for steps, ratings and selection; text for counts,
  prices, durations, distances, timestamps, countdowns and search matches; slider, toggle, checkbox, code box, gauge
  and progress ring styles, and a segmented ring; gestures to swipe an edge, select rows, snap to corners and press and
  hold, each offered by name to VoiceOver too; skeletons, image placeholders, scrims, watermarks and concealed
  content; and banner, empty state, list row, field and QR code. Each component is drawn right to left, and at the
  largest accessibility size where its text grows, in its tests; a state it shows by colour also shows by a shape or
  symbol when Differentiate Without Color is on; what VoiceOver reads of it, and what it offers in place of a gesture,
  is a tested value; and it writes what people do with it to Core's log, once the app turns it on, and never the app's
  text.
- **NamusKitChatUI** (Screens): the model behind a conversation screen, drawing nothing itself and importing no
  backend: through a conversation service the app implements, in its own identifiers, it turns a conversation's
  messages into the values NamusKitUI's conversation views take (each message with its run position, author,
  attachments, quote, delivery status, reactions, edits and any part the app defines, each day's start and the unread
  line), pages older messages, follows changes, keeps the composer's draft, reply and edit, sends, resends, reacts,
  deletes, marks read and shows who's typing, timed out on an injected clock, and makes and answers offers on their
  cards, under an offer policy the app can narrow. Policies say when messages run together and which actions a message
  allows; the app hands over names and media descriptions through directories, and the log carries only redacted
  identifiers.
- **NamusKitChatsUI** (Screens): the model behind an inbox, drawing nothing itself and importing no backend: it lists
  the conversations an inbox service the app implements gives, in the app's own identifiers, as rows (the name a
  directory of people, groups and subjects vouches for, the last message in a few words, its time, ticks, unread count
  and the person's marks), follows the service as messages arrive and names change, filters by unread, groups,
  contacts, folders, the archive, requests and filters of the app's own, and pins, mutes, archives, marks read or
  unread and removes; a muted chat keeps its own unread count but leaves the total. Search finds conversations by
  name at once and messages by their words through a message search the app gives, such as the Search kit's index. A
  name someone gave themselves is kept apart from the row's title, so nobody passes for a contact by taking a
  contact's name.
- **NamusKitChatMessaging** (Screens): the Messaging kit behind the two chat screen kits, so neither imports a
  backend: a conversation service over the messenger and its store, an inbox named from the contacts and the groups'
  members, with mutes in the Notifications kit's mute list and blocks from the Moderation kit's block list, and the
  indexer that keeps the Search kit's index in step.
- **NamusKitCallsUI** (Screens): the models behind a call screen and a calls list, drawing nothing themselves: it
  follows the Calls kit's call center and turns each call into NamusKitUI's values (what the screen says under the
  name, who's on the call from the contacts, which controls it offers, how the connection holds, and whether the full
  screen, a bar or a floating tile shows), carries out what the person asks through the center and through the Calls
  kit's media service for where the sound plays, the camera and adding people, and shows the Calls kit's history of
  ended calls as a calls list. Video calls and adding people stay off until the app allows them, timing runs on
  an injected clock, video rendering stays in the app, and the log carries people and calls only redacted.
- **NamusKitContactsUI** (Screens): the models behind the people screens, drawing nothing themselves: a contact list
  in sections with the requests waiting either way, the blocked and search; a contact's profile with their safety
  number, where the person answers a request, verifies, sets a nickname, mutes, blocks, removes or shares them; and
  invites, the person's own as a link or a code on the screen and someone else's invite or contact card received.
  Each person is a summary in NamusKitUI's values (name, avatar colour, verification marks, presence), followed as
  the Contacts kit's store and the Moderation kit's block list change. Someone new whose name looks like a contact's,
  or a contact whose keys changed, carries a safety notice until the person compares safety numbers again; requests
  and acceptances go out through a delivery the app provides; and the log carries people and invites only redacted,
  never a name, a link or a search.
- **NamusKitMediaUI** (Screens): the models behind the screens that show photos and videos, drawing nothing
  themselves: a full-screen viewer, a gallery grid and a picker. It turns the app's media into items and those into
  NamusKitUI's media values (an image reference, the kind of content with a clip's length, a download's progress, the
  reason a picture isn't showing), groups a gallery by day, month or year, decides which media downloads without being
  asked from what the network costs, pages a viewer through its items while carrying out downloads, saving, sharing and
  removing through a media service the app provides, keeping the person's place as items change, and keeps a picker's
  selection in order within the app's limits. Editing, cameras and playback stay in the app, and the log carries media
  only redacted.
- **NamusKitOnboardingUI** (Screens): the model behind an app's onboarding, drawing nothing itself: a policy orders
  the steps (a welcome, a profile, permissions, the app's own steps and the finish) and says which may be skipped,
  and the person's progress is saved in a Core key-value store after every step, so they come back where they left
  and never see the flow again once finished. Permission steps follow Apple's rules: explain first, one button shows
  the system's prompt, every step may be skipped, a refusal never blocks the app and can show the way to Settings,
  and a permission already answered is never asked again. Notifications come through the Notifications kit's
  notifier, location through the Places kit's locator and the address book through Apple's Contacts framework, each
  shown as NamusKitUI's permission status, with a scripted source for tests and previews. The log carries the app's
  own step identifiers only redacted, never a name or anything the person typed.
- **NamusKitSettingsUI** (Screens): the frame behind an app's settings, drawing nothing itself: each kit and the app
  contribute sections of settings (switches, choices, numbers, text, links, actions and values to read, each with a
  key, a default and the rules its values follow), and a registry keeps them in order and leaves out any made wrongly
  or under a key that's taken. One observable model keeps the person's values in a Core key-value store, storing only
  what differs from the default so a default changed in a later version still reaches everyone, checks and saves each
  change, searches titles, keywords and options, shows a setting only while its condition holds, resets, exports and
  imports, runs actions and streams every change to the kits that follow them. Private settings stay out of exports
  and imports, and the log carries keys and counts, never a value someone typed, a title or a search.
- **NamusKitPlacesUI** (Screens): the models behind an app's location screens, drawing no views and no live maps: a
  place picker that finds where the person is at the precision the app or the person chooses and the places the app's
  search finds near them, with distances never shown finer than the locations behind them; live-location sharing,
  one Places share for each recipient handed to the app's sender, extended, stopped one by one or all at once and
  carried on after a relaunch; and nearby channels, the geohash cell the person is in and the eight around it. Every
  model starts at the coarsest precision, the search is told only the coarse location, no model asks for permission
  by itself, and the log carries places and people only redacted.
- **NamusKitListingsUI** (Screens): the Listings kit on the UI kit, drawing no views: a listing's attributes as filter
  facets and the choices made in them as a query and back, its measures as the UI kit's one number format, a listing
  as a product card's summary (its price a range or per period, and sponsored only by a paid placement while it's
  live), its values as facts, an allowance as a quota, an offer as a request's status and actions, a listing a
  conversation carries as a chat row's subject, and a problem as a field's reason; and the model behind the posting
  form, whose fields are bindings, kept a moment after the person stops, with each choice's options loaded as the
  values they depend on change and errors shown only once a field is left or a submit is tried; and the model behind
  the cards' hearts, bound to the person's saved listings, which says once when one couldn't change; and a chat about
  a listing: one thread for each person and listing, the listing over the timeline with its state, Mark as Sold from
  its menu, and offers that follow the listing's rules. The backend's words are shown as they are; the kit's own, in
  every language the kits ship, are in one value an app replaces as it likes. The log carries the draft and the
  listings only redacted.
- **NamusKitModerationUI** (Screens): reporting and moderation on screen, with no look and no words of its own: the
  operator's reasons offered in NamusKitUI's report form, pinned ones first and titles as the operator words them,
  and what the person chose and wrote filed through NamusKitModeration's desk as a report on what they reported,
  whose ticket comes back to the app; and a content gate that draws a view only where the visibility policy shows it,
  so hidden content, and for now content behind a warning, isn't drawn at all.
- **NamusKitTrustUI** (Screens): how far to trust a person, on screen, with no look and no words of its own: a trust
  assessment's marks as the badges of what was checked, each kind once and in one order, in the issuer's words where
  the kit has none, and never as a seller; and the one status a name shows, official for one of the app's operators
  and new for a new account, as NamusKitUI's highlight in the app's own words, symbol and tone.
- **NamusKitApp** (Scaffold): the frame an app starts from: each part of the app is a module that names the modules
  and capabilities it needs, what it offers and the routes its links lead to, and the app lists its modules once. An
  app model checks the dependency graph, starts the modules in order, each within a time limit on an injected clock,
  carries on when an optional one fails and reports why, tells the running modules when a scene goes to the
  background, and stops them in reverse. A route table turns an untrusted link or notification into a typed route, or
  refuses it with the reason, and hands it to the module that owns it; a root view installs NamusKitUI's theme and the
  log and shows start-up progress and failures. The log carries module and route names, durations and reasons, never
  a link's text or a parameter's value.
- **NamusKitRenderer** (Scaffold, draft): runs an app the Language kit has validated, drawing every node with SwiftUI
  and NamusKitUI's components and themes, and never parsing or checking a definition again. It keeps the app's state,
  holding every write to its declaration (values the app declares kept are saved together at most once per delay and
  within a size limit, to a Core key-value store the app gives, and a data wipe starts the app over); asks the app's
  data loader for each screen's sources, draws the slot for each phase, checks every value the loader reports at the
  door, and asks again once a source's arguments settle; shows screens on stacks, tabs and sheets; and runs action
  lists that belong to the screen that started them, each run within a budget of actions and each call outside the app
  within a timeout on the app's clock. Everything fails closed: a formula without a value hides what it guards, a node
  it can't draw shows its fallback or a placeholder VoiceOver announces, and a capability runs only when the manifest
  declares it, a kit registered it, the app's policy allows it and, unless its kit says otherwise, the person started
  it; a system permission it needs is asked for only from the person's own action. Through seams the app fills, it
  sends an endpoint's requests through a backend client (one over NamusKitAPI's client is included), refusing a
  response past its size limit, offers words or links to share, follows the device's network through a NamusKitRealtime
  network monitor, and applies signed remote settings, fetched again after a failure with a growing wait and kept for
  the next run. Links open in the app through NamusKitApp's routes, or outside it once the person confirms the host
  they really reach. An app host view runs it and pauses it while the scene is in the background, or a NamusKitApp
  module loads it as the app starts. The log carries identifiers, counts, kinds and node paths, never a value, a word
  or an argument.
- **NamusKitRendererTesting** (Scaffold, draft, for test targets and tools only): an outline of what the renderer draws
  for a screen, as text: each node in order with its properties, modifiers and accessibility, the rows a list draws, a
  data source's phase and any fallback, so a golden pins what a definition means on screen without depending on pixels.
  Its tests count the work the example apps take (the nodes and rows drawn, each formula's steps, the definitions'
  nesting and lengths, the longest run) and hold it to a committed table that changes only when a run sets
  `NAMUSKIT_UPDATE_BASELINE=1`; each limit the table measures cites its numbers.
- **NamusKitCoreTesting** (Scaffold, for test targets only): test doubles for Core's seams, built with Core alone so
  that a kit's tests need nothing above it: a manual clock that moves only when the test moves it and tells when code
  has started waiting, an immediate clock that records each sleep, secret and file stores that fail the operations a
  test picks, a wait until a condition holds that only the suite's time limit bounds, a seeded random number
  generator, sample text that breaks code assuming one byte per character, and the one writer of the relay vectors: a
  check that the committed cases of one area are what the kit makes.
- **NamusKitTesting** (Scaffold, for test targets only): test doubles that fill the other kits' seams: everything in
  NamusKitCoreTesting, which it re-exports, a stub HTTP server inside the process that records requests and gives a
  route for the API kit's client, and identities and keys from a seed.

## Relay modules

[`relay/`](relay/README.md) holds the server side for apps built on Nostr: Go packages an operator composes around a
relay, such as a write policy made of rules, a search relay, a blob server for photos, a matcher for saved searches,
moderation, backups and monitoring. They work for any app: its hosts, word lists, keys and limits are settings the
operator gives. They're part of this repository under the same licence, but not of the Swift package, so an app that
links a kit builds none of them.

They need Go 1.26 or later, and no Apple platform. From the repository's root, this checks and tests them all. Once Go
has fetched the two modules they depend on, it needs no network, and no relay running:

```sh
go vet ./relay/... && go test ./relay/...
```

Nothing deploys from `relay/`: no test or CI job there reaches anyone's server. An operator builds the commands and
runs them with settings of their own, and a command reaches only the servers those settings name.
[docs/KITS.md](docs/KITS.md#relay-modules) lists the packages by level, and [relay/README.md](relay/README.md) says
how they're built and the rules they follow.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md): how to build and test, the checks CI runs on every pull request and how to run
them yourself, the publish guard to turn on before your first push, the release gate, and how NamusKitNostr is checked
against another Nostr implementation. The vectors a relay's tests read are made again with `Tools/relay-vectors/run.sh`,
as [relay-vectors/README.md](relay-vectors/README.md) says. To report a vulnerability, follow [SECURITY.md](SECURITY.md)
instead of opening an issue.

## Licence

MIT. See [LICENSE](LICENSE). The data others published that the repository holds for its tests and tools, and the
packages NamusKit fetches, are listed with their notices in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
