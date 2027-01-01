# Changelog

Notable changes to NamusKit are written here, in the format of [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html), with the rule for 0.x versions in
[CONTRIBUTING.md](CONTRIBUTING.md#public-api-and-versions).

## [Unreleased]

### Added

- **The relay module:** the server side of an app built on Nostr, for an operator to compose for any app, now has a
  program for a search relay, saved-search alerts and moderation, beside 0.1.0's write policy, blob server, backups and
  monitor, and one that renders the files an instance runs with. The gate and the push relay have packages but no
  program yet, and nothing deploys from `relay/`. README.md introduces the modules, [docs/KITS.md](docs/KITS.md) lists
  every package by level, and [relay/README.md](relay/README.md) says how to test and change them, who runs as whom and
  how their security works; layout tests hold those lists, links and commands to the tree (ec528bad4, 1b01d5c9a,
  216d2670b, 221c9b059, 4f3c870f7, c0b4ba135, 02549e76a, 48a69f671).
- **The relay module:** the `search-relay` command, a read-only relay that searches an instance's listings (NIP-50). It
  serves only once it holds every listing its relay stores, read through the relay's own scan, then follows new
  listings, deletions and the ban list, and takes its moderation's orders on a control socket. A search gets its results
  in rank order, each event in the bytes the relay stored, then an EOSE, with no live updates; COUNT (NIP-45) counts the
  listings its filters find together; an EVENT is refused. Each refusal names its rule, and its NIP-11 document gives
  the limits it keeps. Its profile must give `budget.filtersPerRequest`, and its command line `-client-address-header`,
  the header its front gives each client's address in, so each network and site spends a read budget of its own. A
  changed profile is loaded again without a restart. Its log holds hourly counts, never a client's words, places, keys
  or address (40b5a155d, 69610d521, 9c7bad1e7, a72b079f2, c5ae84bc3, c1bf55a11, 8e35eb6d5, 1ee508cbd, 9346c2918,
  57ac20437, c66c7f881, a4bdd8de8).
- **The relay module:** for a program that mirrors its relay or answers clients, `nostr` reads what a client sends
  (`ParseClientMessage`) and writes a relay's EVENT, EOSE, CLOSED, NOTICE, OK and COUNT, and `ParseRelayMessageStored`
  and `follow`'s `RunRaw` keep each event's JSON as its source gave it. `search/doc` and `search/index` keep those
  bytes, and the index gives all it holds, drops what its relay no longer has, and counts several queries together
  (169ede1e4, 371a5fbd8, b4c54a445, 61cf9bd55, af41a9e1b, 987e3aeb6, 6147bba50, 29b849001, 0774e9b09).
- **The relay module:** the `area-matcher` command, which sends the alerts of a search a person saved while their app is
  closed. A device leaves, renews and takes back a watch with requests its owner signs (NIP-98), each taken only once,
  as NamusKitNostr's `AreaWatchRegistrar` sends them. The first new listing in the area alerts at once, and those that
  come within the watch's quiet period alert together at its end: one sealed push through the operator's push relay,
  naming the watch by a digest (`watch.AlertID`) and giving a count. A listing its seller deleted, that expired or that
  the relay's moderation took down never alerts. A restart carries on from each watch's pace, so it neither drops an
  alert that waits for its quiet period to end nor sends one early; one still waiting for the push relay as the matcher
  stops is lost (21ac843b6, 6bcc32b5c, e688f8ead, 297527eec, 39cf0b35c, b9fab9ab6, 669eef8f7, 74eef9dd7, c91441444,
  bd16b80b5).
- **The relay module:** parts the matcher is made of: `removals`, which remembers the deletions and evictions a service
  that follows a relay must honour; `replay`, a bounded memory of what was taken, each until it expires, which the blob
  server's authorizations now use too; and a watch's pace (`watch.Pace`), which `watchstore` keeps beside the watch and
  `watch.NewThrottle` carries on from. `push.IDRule.Takes` says whether a template takes an ID (b0fcc7706, e948ab66a,
  7a49698c8, 75f02a2ce, fb4926da5, 376950470, 2fb75bfcc, 56c08cde1).
- **The relay module:** the `mod-worker` command, a relay operator's moderation. It takes the reports wrapped to its
  report key and the drafts the relay's own services write, opens a case for each, answers the reporter at once from the
  operator's key, and deletes the report's wrap from the relay. It carries out staff's takedowns and bans: it seals what
  a takedown removes into the case's evidence, bans and deletes it, evicts it from the search relay, publishes or
  withdraws the operator's labels, and tells the author and the reporter privately. It carries out requests to vanish
  (NIP-62), and a stuck one stays open in the queue. Each minute it checks the cases' clocks and posts each warning,
  page and missed clock to the operator's webhook once, for whoever the rota names. It serves the data-rights export
  route on loopback, and shreds case material whose retention, and any legal hold, has ended. It can't reach the write
  policy's hold store, the blob server, a cache or the push relay yet, so a plan that needs one, as an automatic hold,
  an approval and a rejection do, is refused whole before anything of it runs; and a takedown doesn't remove a listing's
  photos yet: staff ban each by its hash. Its log holds hourly counts, and a fixed line for what fails (48b9a31ed,
  b0ea08622, a9b0343e7, fb8a1abc3, ff0435c99, e5699a14d, 0ac6de095, 30fc5a2d9, 7a688dd58, c40a43997, eb4cf5803,
  7119d2efd, c5c6c6055, 3d3eb234a, 756ef4056, 05033f2ee).
- **The relay module:** staff give the moderation worker orders over a channel of its own (`staff`), on a private Unix
  socket with no listening port, which each member reaches through SSH as their key's forced command; the command's
  documentation gives the restricted `authorized_keys` line each key needs. Each request is signed by the member's own
  key, which the worker's `control.members` lists, and recorded under their name before it's carried out; a takedown, a
  rejection or a ban needs a reason from the operator's catalogue. `modctl` is the command a member runs on their own
  machine: it lists the queue, shows a case, approves, rejects, takes down, bans, carries out a request to vanish, moves
  or refers a ticket, and opens evidence, also what's sealed to the offline evidence key. Neither that key nor the
  member's leaves the machine. It prints keys, events, addresses, devices and blobs as hashes that change each run,
  unless `show -show` asks for the one case, and then quotes any value a terminal could act on. Other programs use
  `staff.Client` (8c908ae86, 1d2ba00d5, 7681bd9e5, 81bfa4c86, 86c4e4721, 3f2206c18, 4524dd24f, 7b83eb10a, 97805c046,
  84bdca0b8, eda3288ec, 01c38e0a6, 509064f17, 18fa7abcb).
- **The relay module:** `render`, and the `relay-render` command, turn an instance file and its profiles into the files
  a host runs the instance with: strfry's configuration and its write-policy plugin, one systemd unit for each module
  with its limits, the hourly prune and its timer, the users and folders, the relay's NIP-11 document and the tunnel's
  routes. `relay-render -against <folder>` prints how they differ from the files as they are. It deploys nothing. A
  prune that hangs or is frozen is ended after 45 minutes, so it can't stop the next ones (71683d739, 8b07086a0,
  52dd7ea0f, e0edd9c1b, a6549f7ce, 561536b03, ee5c173a4, 019a121f4, dae1e575a, a79b5a2e3).
- **The relay module:** in a render, the services that share the relay's files (the relay and its write policy, its
  prune, the search relay, the blob server and the moderation worker) run as one user, `<name>-services`, so each can
  open the database, the ban list, the ticket drafts and the control sockets it shares; the gate and the push relay have
  users of their own. Each unit keeps its service from seeing the folders, sockets and keys it has no use for, and from
  tracing another or reading its memory. The services read the relay's stored events through its own scan, so a second
  crowded with events is read whole. An instance's secrets must be in `/etc/relay/secrets`. The package's documentation
  says what these walls leave, and which paths each command's configuration must name (4661098a8, 1970b1742, e597136b3,
  e3103009e, 45ab5db4b, bfb25331b, c6cccec7a, be28dc93c, b2ed9f582).
- **The relay module:** the render refuses what wouldn't run. It builds the write policy's profile with `relay-policy`'s
  own rules, now the package `policy/rules`, so a profile the plugin can't build is refused at its path; and it refuses
  a data folder systemd would read as another (`ErrDataFolderNotPlain`), and a search relay or a moderation worker with
  no relay. It keeps each module's data in the folder the instance names (65e152b5b, 323a81a7c, 198fd008a, 3e1a48509,
  6d6db435a).
- **The relay module:** an instance file can give each module's limits of memory, processor time, tasks and open files
  (`resources`), the catalogue in force for its write policy (`catalogue`), and the header its front gives each client's
  address in (`clientAddressHeader`), which the relay may name and the search relay must. A name strfry can't match, one
  with a capital letter, `^` or `_`, is refused, since the relay would count every client as one network; and the
  rendered NIP-11 document publishes a network's write bucket only when the relay names a header (4c573ca09, 2cd9bc5e4,
  a9a777cd5, c3316455f, 9f71bb8c6, bf91e482b, 323a81a7c).
- **The relay module:** a write policy can screen text with its `content` rule: it reads an event's content, tags or
  profile fields with a text screen, and refuses, holds or flags each class of finding. A refusal gives the configured
  words, the rule and the field, never the text matched. It holds an event it couldn't read whole, refuses a profile
  whose metadata isn't one whole JSON object, and refuses a reserved name from any key but the operators'. A flag
  accepts the event and, with `relay-policy --drafts <folder>`, leaves a ticket draft for the moderation worker; a
  listing with a very long identifier is flagged too. `relay/templates/policy/public-listings.json` is a profile to
  start from for public listings, with a sample screen and empty lists of operators and moderators, and a profile's
  `notes` say what to review in it (06e6e97a8, fdd6383a5, 757b2fba7, dead736a3, 79c8f9630, d1a8cd73f, b370583dd,
  0e9f4f2ae, e8ff64633, 86209cc58, 33e729300).
- **The relay module:** a catalogue may name its price bands (`priceBands`); one that names none uses the kits' standard
  1-2-5 bands, and an empty list means none (85bb190c6).
- **The relay module:** `notices.TicketUpdate` writes every ticket update the kits read: a failed ticket, an automated
  decision, reasons with their details and each state of an appeal (0882301c4).
- **The relay module:** parts its programs share: `httpserver`, one HTTP server with every time and size limit set,
  which refuses a limit of zero; `relaylink`, how a program reads its relay; `webhook`, which posts JSON to an
  operator's webhook with no redirect and no URL in any error; `webfolder`, whether an address stays in a server's
  folder; `control.ListenSocket` and `DialSocket`, for a private socket with a protocol of its own; `keyfile.LoadFile`;
  and one rule each for a service's URL, an https origin and a header's name (`config.IsServiceURL`, `IsOrigin`,
  `IsFieldName`) and a public key (`nostr.IsPublicKey`) (49c99d9ca, 0a90b8ed5, 11cc67658, 9d526c431, 2937d555c,
  0ec42522d, 15ef3bcea, dfac621d6, 7d5033beb, c965da440, dc8c48bbf).
- **The relay module:** `harness`, test support that runs a whole relay for a test. `Start` runs strfry 1.1.3, built in
  Docker from its pinned release, with the real write policy as its plugin; `StartFake` runs the same flow on a stand-in
  for strfry, with the same write policy and no Docker. What the modules rely on strfry to do is recorded in
  `relay/harness/testdata/strfry-facts.json`, and the stand-ins and the kits' store-rules vectors are held to it
  (2578a781a, 22d4b9a68, 86f171a42, 813b0e123, cd9681883, 89cf9aacc, c5ae05abc, 1ed681c90).
- **The relay module:** end-to-end tests show the modules work together: a listing posted, found by search, approved,
  taken down, deleted by its seller and kept out of a restored backup; a report and its answers; a request to vanish; a
  listing held once enough known people report it; a saved search's alerts; a stranger's push proved by a gift wrap; and
  a monitor's alerts. They run on a fake relay in every test run, and on strfry itself only in CI's harness job
  (7eb8135c5, 0b158ba40, a224b0b54, 557411324, 145cb340d, 0773084e8, 39cf067d1, 3bb6d3900, 912330cfd).
- **The relay module:** fuzz tests, with checked-in seeds that a plain `go test` replays, hold every strict reader in
  `relay/` to its documentation: Nostr's messages and credentials, the write policy, uploads, search texts, reports,
  profiles, configurations, the staff channel, the journals and the render. `testkit.Never` checks that a log holds none
  of a test's keys, addresses, places, words or events, and each command has a test built on it (afcf1c1ee, 9ef974242,
  8f6cf8924, 26d810df4, ebd27d6bb, a71924c07, 4b1b7c86d, 997343731, 5a924c214, 71644e658, 7f6bb9e35, 34ea21212,
  69bf11bab, 8f062070c, 1da698ed4, 597e76140).
- **The relay module:** its tests read the kits' relay vectors, 24 of the 26 areas and 705 of the 728 cases, so they
  fail where the relay and the kits disagree. App Attest's client data and push passes wait for the gate and push relay
  that read them, and a layout test fails when an area is neither read nor listed with its reason (537ad2141, f4b64618b,
  d437f31bf, 097434e41, 8d73f9a45, 6e4dffa84, 83a7243f0, 8fd2ebace, cd1f8feed, 782cbdd3b, d7c60499d, 27cd151e2,
  b27f9adf5, 9e0f3f9f6, 44164ab74, 0882301c4, 08789bb28, c791fd377, 527c055d8, 35647263f, 4af17bf63, d2604ce4b,
  22d4b9a68).
- **NamusKitListings:** `ListingVisibility` decides which listings a person sees, from NamusKitModeration's
  `VisibilityPolicy`, their block list and what the operator denies and labels. Give it to `AreaListingService`, and its
  searches and reads leave out blocked sellers and words, and listings the operator removed or holds; one behind a
  warning comes with the new `Listing.warning`, for the screen to show first. People still read their own listings, with
  the decision on them (e8ad71e19, 59c6339ee).
- **NamusKitListingsNostr:** `NostrListingService` takes the app's moderation (`NostrListingService.Moderation`): the
  policy, the person's block list and the app's `OperatorFeed`. Its searches then leave out what the policy hides, and
  the operator's public labels "removed", "held" and "warning" become each listing's `ListingModeration`
  (`ListingModerationLabels`), with no reasons, which a public label never carries (8119471e7, 88e4f1f3f).
- **NamusKitListingsUI:** `ListingWords.reportCatalogue(locale:)` gives the six reasons to report a listing as a
  `ReportCatalogue`, a report desk's fallback. Report a listing with NamusKitModerationUI's `ReportFiling` on the new
  `Listing.reportSubject`, as the listings guides show (431db84e9, 7e47fdf30).
- **The repository:** CI's macOS job and the release gate first run a short suite by itself, `MachineCanaryTests`, which
  checks what the drawn tests assume of the Mac they run on. If it's red, that Mac differs from what they assume, and
  your change is probably not the cause: the failure says what differs and which tests it breaks, with the Mac's macOS
  version, motion and transparency settings and display scale, and the whole suite doesn't run. The iOS job builds and
  tests in steps of their own, and the release gate's iOS run is unsigned, as CI's is (d947123ef, 485c0ed48, be628cb86,
  00563bcfe, 65ac28170).
- **The repository:** a CI job, started by hand only, runs the relay module's tests against strfry itself, with Docker
  required (03b8c1d7f, 02dc05569).

### Changed

- **NamusKitListings:** a listing's moderation is a `ListingModeration`, which holds NamusKitModeration's
  `ModerationDecision` beside the fields at fault and the category the listing was moved from, so an app handles one
  decision type for everything it shows. Source break: the kit's own `ModerationDecision` is gone; import
  NamusKitModeration for it. "Recategorized" is now the `amended` outcome, and an appeal's end its `deadlineDate`
  (9096099b1, 6aa6c47df).
- **NamusKitListings:** a listing is reported through NamusKitModeration's `ReportDesk`, on `Listing.reportSubject`, and
  no longer through the listing service: `InMemoryListingService` now throws `unsupported` for a report, as every other
  service does (2ec42bea5, 784fd4bd4).
- **NamusKitListings:** a listing centre's files are version 2. A store from 0.1.0 opens as before, but a report it had
  queued offline is dropped unsent, with a notice in the log. 0.1.0 leaves version 2's files as they are (2ec42bea5).
- **NamusKitListingsNostr:** the operator's labels are read only through the `OperatorFeed` given in
  `NostrListingService.Moderation`. After upgrading, give the service its `Moderation`, or its listings carry no
  decision: the moderators' keys in its configuration are no longer read, nor labels in the earlier namespace's own
  outcome words, with their reasons (88e4f1f3f).
- **NamusKitNostr:** `InMemoryRelay` keeps an event that expires after it's kept, as strfry does: it stays in
  `storedEvents` and keeps out an older version of its address, and an expired event sent again is refused as expired,
  not as a duplicate. A subscription and a fetch still leave expired events out (e813ff939).
- **Relay vectors:** store-rules' expiry cases describe a relay that keeps an expired event until it deletes it:
  `an-expired-event-stays-kept` and `an-expired-version-keeps-out-an-older-one` replace `an-event-leaves-at-its-expiry`
  and `an-expired-version-gives-way-to-an-older-one`, so a relay's tests that read the vectors need the new names. The
  listing-reasons cases give the relay templates' real rule names and words; what each is read as is unchanged
  (e813ff939, 5a1dd3b38).
- **The relay module:** `blob-server` refuses a limit of zero in its configuration's `limits` as it starts, where 0.1.0
  read it as the default. To keep a default, leave its limit out (eaaa75956).
- **The relay module:** `relay/templates/search/listings.json` gives the limits a search relay's profile requires, among
  them `budget` and `maxMessage` (a72b079f2, 1ee508cbd).
- **The relay module:** the size rule names the tag it refuses, as in `[size.tag-value@title]`, so an app can show which
  part of a listing is too long (8e1eab9d3).
- **The relay module:** a program's log holds what goes wrong, not what goes right: `follow` hands its states to
  `OnState` alone, and `reload` logs only a load that fails, so `relay-policy` writes no line as its rules or ban list
  change (b936b2c9b, 20dc25ed4).
- **The relay module:** source breaks for a program built on its packages: `profile.Options.Secret` says only whether
  the instance names a secret, and gives no path; `quota.New` takes `func() quota.Stored`; and `watch.NewThrottle` takes
  a `watch.Pace` (d82f62277, 8d5769758, fb4926da5).
- **The repository:** the documentation website's pictures are AVIF, about a sixth of the size they were as PNG, so
  adding the package downloads less once the site is published with them (e4418234c).

### Deprecated

- **NamusKitListings:** the names 0.1.0 had for a listing's moderation and reports keep working for one minor version,
  and each one's message names what replaces it: `ListingModeration`'s `outcome`, `reasons`, `decisionDate`,
  `isAutomated` and `appeal` (use `decision`), `recategorized` (use `amended`), an appeal's `endDate` (use
  `deadlineDate`), `InMemoryListingService.decide` with a bare decision, and `AreaListingService`'s `hiding:` (use
  `visibility:`). `ListingReport`, `ListingCenter.report`, `ListingService.report` and the requests' `report` cases
  report nothing and throw `ListingsError.unsupported`: use `ReportDesk.file(_:)` (6aa6c47df, e8ad71e19, 2ec42bea5,
  784fd4bd4).
- **NamusKitListingsNostr:** `NostrListingService.Configuration.moderators`, `ListingEventFormat.moderationNamespace`,
  and `ListingEventCodec`'s `label(_:for:by:)` and `decision(from:)`: use `NostrListingService.Moderation` and
  `ListingModerationLabels` (88e4f1f3f).
- **NamusKitListingsUI:** `ListingWords.reportReasons`: use `ListingWords.reportCatalogue(locale:)` (431db84e9).

### Fixed

- **The relay module:** a relay takes priced listings as the kits write them. Its listing rules refused every priced kit
  listing, at its price's band labels; they now accept the bands the price, or its range, reaches, and read required
  attributes from the listing's `spec` tags (85bb190c6, 3c15ff880).
- **The relay module:** a price range's upper amount (`price_max`) is checked: one below the price or with too many
  digits is refused, and a range that reaches outside its category's usual prices is held for review (53f94605e,
  753b74db8).
- **The relay module:** a search for a number, such as 100, no longer finds every listing whose price falls in the band
  from 100. A price's band labels still match exactly as labels (17b41b386).
- **The relay module:** `relay-policy` refuses a banned event from the very next one it's asked about. Before, a listing
  sent again within a second of its takedown could be taken and stay on the relay (409b91e30).
- **The relay module:** when two members of staff decide one case at once, only the first decision is carried out: the
  second bans, deletes and tells no one. `executor.Run` refuses such a plan before its first step (`executor.ErrStale`),
  and a request to vanish taken twice at once is carried out once (b9e9d2507, 6ec453636).
- **The relay module:** `relay-monitor` finishes and records the alerts it's sending as it stops, so its operator isn't
  told twice after a restart (317be0f53).
- **The relay module:** intake never picks a report catalogue's words in another script: someone whose languages are
  Simplified Chinese, then English, gets English, not Traditional Chinese. And a report of a listing's photo keeps the
  listing it belongs to (9e0f3f9f6, 44164ab74).
- **The relay module:** `nostr` reads the `replaced:` and `deleted:` answers relays give as reasons with those codes, as
  the kits do, not as plain words (8fd2ebace).
- **The relay module:** a photo's address with a port and no host, such as `https://:443/x.jpg`, is refused in a listing
  (53ab84a8d).
- **The relay module:** a file it refuses is refused alike on every reading and within the same bounds: a push profile
  or template set gives at most 16 faults, and a report catalogue's and a blob server's faults keep one order. A word
  that only ends in "bearer", as in `bearerbearer <token>`, isn't taken for an inline bearer token, and a ticket draft
  that couldn't be written back is refused as it's read (971be186c, ca481b755, 29422a706, 4e2b104aa, 1604e8ded).
- **NamusKitUITesting:** a test run that draws many views off screen no longer stops the process: each view is let go of
  before its drawing returns, where thousands stayed in memory before (7ac367b97).

### Security

- **The relay module:** every HTTP server sets its header, read, write and idle timeouts and a header size limit, and
  bounds each request's body; the blob server reads none past the largest blob or report it accepts. Layout tests refuse
  a server without these bounds (bdd681063, eaaa75956, 1cc8efbfd).
- **The relay module:** what strangers send can no longer fill a service's memory. The write policy's facts are bounded
  (`relay-policy --max-facts`, a million by default, and `--max-held-bytes`, 256 MiB): past the first it forgets only
  facts whose loss makes no rule looser, and keeps taking what its rules accept; past the second it refuses only an
  event to hold. A blob server keeps at most `maxStoredBlobs` blobs for each namespace, a million by default, and
  answers 507 past it; the case journal (`MaxCases`, `MaxTraces`) and the evidence store (`MaxObjects`) refuse past
  theirs with `ErrFull`. A journal or index that already holds more still opens (d65ff3ca8, c94859c72, c0623e32c,
  c494f5967, 8d5769758, 002fe7fdf, 0373687ed, f4fc74055, 13ff2cd8c).
- **The relay module:** a blob server's list of a key's blobs reads only that key's own, so asking for lists can't slow
  the server for everyone (9dbc2efcf).
- **The relay module:** a listing's photo whose address starts with an accepted photo server's folder but leaves it as a
  browser reads it, by `..`, `%2e%2e` or a backslash, is refused, and so is a tag's URL that ends in `..` and a space
  (2937d555c).
- **The relay module:** a control socket or its folder that belongs to another user is refused (`ForeignOwner`), so
  another user's socket can't stand in for a service. A control command run as root now refuses the services' sockets:
  run it as their user (41f3689dd).
- **The relay module:** only `keyfile` reads the path of a secret's file (d82f62277).

## [0.1.0] - 2026-12-31

The kits had no versions before 0.1.0 and were used from `main`. This section lists what changed on `main` after commit
53b649c84 (23 December 2026) that code built on an earlier `main` notices.

### Added

- **NamusKitCore:** `PersonID`, one way for every kit to name a person, by the app's own text for them. It's never
  empty, compared and handed back but never shown, `Codable` as that text, and written to a log only with `redacted:`
  (32e81f801).
- **NamusKitCore:** erasing everything first asks servers to delete what the app put there. Steps in the new
  `DataWipe.Phase.withdraw` run before every other step, and by default nothing is erased while one fails: the wipe
  stays pending, so the person can try again. `run(withdrawing: .skipFailed)` erases anyway and lists the withdraw steps
  it went on without in `Report.skippedWithdrawals`, and each failure names its phase (`Failure.phase`) (02a59e71b,
  8624165a2).
- **NamusKitCore:** `KeychainSecretStore` can keep a secret in iCloud Keychain, so it reaches the person's other
  devices: `.whenUnlockedSynced` and `.afterFirstUnlockSynced`. Nothing syncs unless the app chooses one of them. Reads
  and removals find an item whether it syncs or not, and `removeAll()` also removes synced items, from every device they
  sync to (d6adde2fa, 7026ffe29).
- **NamusKitIdentity:** `KeyRing`, one keychain store for every kind of private key, such as identities, signing keys, a
  Nostr key or an app's own `StoredKey` type, each under a namespace of its own. It reads back every key it writes and
  throws `IdentityError.notSaved` when the store didn't keep it, so an app never holds a key that's gone at the next
  launch; it never makes a key over one it can't read, as before the device's first unlock; and `wipeStep()` removes its
  keys in a data wipe (b12728467, 133d6dbe8).
- **NamusKitIdentity:** `PassphraseSealing`, which seals any secret with a passphrase as a `SealedSecret` (scrypt and
  XChaCha20-Poly1305), at a `PassphraseStrength`: `.standard`, 2^16 with 64 MiB, by default, or `.strong`, 2^18 with 256
  MiB, the most that opening takes unless the app allows more (dbd332719).
- **NamusKitIdentity:** `InstallAttestation`, a proof that a request comes from a real install of the app, through App
  Attest behind a port (`AppAttestService`, `SystemAppAttest`, `AppAttestError`). The first proof attests a new key and
  later ones are assertions; the attestation goes with each `Proof` until the server knows the key
  (`serverKnowsKey(_:)`, given the key ID it accepted); proofs asked for at once ask Apple once; and a key the device no
  longer holds is replaced, while one Apple couldn't be reached to attest is kept for a later try.
  `AttestationClientData` is the client data a proof is over (153e6525e, f3569b64c, e89cf25a7, 748b3cef8, 772a228f4).
- **NamusKitAPI:** `Endpoint.followsRedirects`: an endpoint that sets it to false follows no redirect, as a lookup that
  must not be sent on to another server does; true by default (cf9e5e726).
- **NamusKitNostr:** `Event.Address` and the `a`, `d` and `k` tags; a builder for NIP-09 deletion requests; `ListEvent`,
  for NIP-51 lists with private items sealed to the owner's own key; and `BlossomClient`, which uploads a blob after a
  preflight, fetches one checked against its hash, asks whether a server keeps one (`exists(_:)`), has another server
  copy one (`mirror(_:to:signedBy:)`, BUD-04), deletes one, gives a blob's `canonicalURL(of:)` and signs a kind-24242
  authorization for each attempt (75dc75781, 716258286, d2baa5c3f, b8636a22e).
- **NamusKitNostr:** `NostrSigner`, the one seam that signs, seals and opens with a person's key wherever it's kept,
  such as in a signer app that takes a while or asks the person; `LocalSigner` for a key in memory; and `SignerError`
  for a signer that refuses, can't be reached, times out or answers wrongly. Gift wraps, lists, relay logins and Blossom
  uploads and deletions all go through it: `GiftWrapping`'s `wrap(_:for:sealedBy:tags:at:mining:clock:)` and
  `unwrap(_:with:)` are async over any signer, and a message whose seal would be too long to send is refused before the
  signer is asked (0c02abb91, 85f397954, fef150f8d).
- **NamusKitNostr:** publishing under a plan. `RelayPool.publish(_:plan:)` takes a `PublishPlan` (the relays, which of
  them must accept, the write's priority, a budget for proof of work, and the answer that means held for review) and
  gives a `PublishResult`: each relay's answer, the relays the event was deferred at, one `PublishVerdict`, which is
  accepted, held, retry after the wait the relay asked for, make it again (too old, or for more work), or refused, and
  `rateLimit`, the one reading of whether a retry is a rate limit, from `rate-limited:` answers and the pool's pauses
  of relays' writes, with how long to wait. `RelayReason` reads what a relay's answer means (`meaning(held:)`), the rule
  and field it names and the wait it asks for, from the `[rule@field retry=N]` a relay adds, and
  `RelayPool.Configuration` sets the limits assumed for a relay that publishes none (`assumedMessageLength`,
  `assumedOldestAccepted`) (a2ea54d5f, f45020b67, aa9b44e9e, a3fc99e48, 142c5feac, 86066b0df).
- **NamusKitNostr:** `ProofOfWork` (NIP-13), which mines an event toward a number of zero bits, 8 by default, for a time
  limit, then settles for fewer rather than wait; `GiftWrapping` mines the outer wrap when asked (`mining:`), so relays
  that ask for work take a private message (c2aa12b98, b54ab4604).
- **NamusKitNostr:** reading on. `ReadCursor` keeps how far reading got at each relay, so a subscription with `resume:`
  asks a relay only for newer events after a relaunch or a reconnect (by default with 30 minutes of overlap, and a day
  back at most), moving on only once the relay has sent all its stored events. `RelayPool.fetch(_:on:pageSize:after:)`
  reads a `FetchPage` at a time, newest first, and carries on with a `FetchCursor` after a relaunch, never giving an
  event twice; `Filter.search` (NIP-50) goes only to relays that list it; `RelayPool.count(_:on:)` (NIP-45) gives each
  relay's `CountResult`, and whether it's an estimate; and `FilterPlan` splits filters to a relay's published limits
  (19e09fc29, a847ab96e, 4def23d2c, 77aa711c2, 9ff5304ff).
- **NamusKitNostr:** `CurrentEvents`, the latest version of each replaceable or addressable event, with deletions and
  expiry applied, and `Event.expirationDate` and `isExpired(at:)` (NIP-40) (bb3578144, 5e1c134f2).
- **NamusKitNostr:** what relays say about themselves. `RelayInformationFetcher` reads a relay's NIP-11 document, keeps
  it a day, and reads the relay's clock from its answer, so events can be dated by the relay's time even on a phone
  whose clock is off. A pool given one (`RelayPool(information:)`) keeps each relay to the limits it publishes
  (`RelayLimits`), or to `RelayLimits.conservative` when it publishes none, and `RelayPool.information(for:)` gives the
  `RelayInformation` it read. `NostrAddressResolver` looks up and checks name@domain addresses (NIP-05, `NostrAddress`)
  over the app's own network route, follows no redirect, and keeps the names it found for a day at most, under one
  settings key (a41bc6cb0, ca4f04a9f, 64b78ef32, 0084ddba1, c67fa2758).
- **NamusKitNostr:** share links and people. `NostrEntity` reads and writes nprofile, nevent and naddr links (NIP-19),
  keeping only ws and wss relay hints, and never takes a secret key (nsec) for a link; `PersonKeys` maps an app's people
  to keys, with `PersonKeys.npub`, where a person's ID is their key's npub, as the default; and `Event.Kind` names
  request to vanish (62), report (1984), mute list (10000), HTTP authorization (27235), app data (30078), and classified
  listings (30402) and their inactive form (30403) (4047f1af3, 46d5df97b, a35ab8c3f).
- **NamusKitNostr:** deletions and leaving. `Event.deletionTargets` reads back the IDs and addresses a NIP-09 deletion
  names, and `UnsignedEvent.deletionTargets` what one takes before it's signed;
  `UnsignedEvent.requestToVanish(from:by:reason:createdAt:)` asks the relays a `VanishScope` names, or every relay, to
  forget a key (NIP-62); and `DataWipe.Step.nostrDeletion(of:relays:signer:journal:)`, for each `DeletionTarget` with
  the relays it went to, and `DataWipe.Step.requestToVanish(from:relays:signer:journal:)` send them in a data wipe's
  withdraw phase, so nothing on the device is erased until each relay has taken its request or refused it for good. A
  relay that can't be reached holds the wipe back (`NostrError.requestNotTaken`), each request is kept as soon as it's
  signed so the wipe sends the same one when it runs again, and a relay the pool has none for, such as one the app has
  since dropped, is reached through the pool's `makeRelay` (8c2b6fa3b, baf80b7c8, 03e75ad9c, 01518b5a4, fccebfe1c,
  ca1f31539, e007072e7).
- **NamusKitNostr:** relay logins (NIP-42) through any signer, including one kept outside the app that takes a while or
  asks the person: `RelayCredential(signer:loginTags:)`, for `Relay`'s `credentials:` and `setCredentials(_:)`, with
  extra proof tags made for each challenge from its `LoginContext` (`LoginTags`).
  `RelayCredential.attested(signer:attestation:tagName:label:proofMade:)` adds NamusKitIdentity's proof that the login
  comes from a real install of the app, bound to that relay, challenge and key, and a device that can't attest logs in
  without it. `Relay.otherFrames` gives the relay's messages of a type the kit doesn't read, as `OtherFrame`s
  (f92c617b9, 1a2d1728d, 772a228f4, 87b690991).
- **NamusKitNostr:** a key backed up with a passphrase (NIP-49): `PrivateKey.ncryptsec(passphrase:strength:security:)`
  writes a backup that this or another Nostr app restores with `PrivateKey(ncryptsec:passphrase:maximumStrength:)`,
  which opens backups sealed at up to 2^18 by default (`KeySecurity`); and a `PrivateKey` keeps in a
  `KeyRing<PrivateKey>` of its own, beside the app's other keys (fd7d75f8e, 857e0490c, d74bf93a4).
- **NamusKitNostr:** `RelayPoolTransport`, an Outbox transport over any relays: it signs each event as it sends it,
  sends the same event again after a lost answer or a relaunch, so relays never get it twice, starts sending while a
  relay is still connecting, and leaves an item for later at a relay the pool deferred it at. When a destination's keys
  change, `removeKeptEvents(for:)` drops the events kept for its items, so after the outbox's `resend(to:)` each of its
  undelivered items goes again sealed to the new keys. `Outbox.Item(id:destination:event:priority:)` makes the item for
  an event, and an edit made offline to a replaceable event takes the place of the version still waiting to go
  (ee8aa5798, 87fbc5f8c, bebfbb975, 09edc3f44).
- **NamusKitNostr:** safety events. `ReportEvent` (NIP-56) reports a person, an event, an address or a blob, with what
  holds a blob and where it's kept (`ReportEvent.Target.blob`, `ReportEvent.Holder`); `LabelEvent` (NIP-32) reads and
  writes labels about events, people, addresses, relays and topics, counting an `r` tag as a relay only when it holds a
  ws or wss address; events give their self-labels and their `ContentWarningTag` (NIP-36); and `OperatorDocumentSource`
  reads the documents an app's operator signs, keeping its last valid copy for when no relay answers, which a data wipe
  removes. The article "Safety events" covers them (e901275f8, c1528cfda, edb8fb380, 8cf60fcaa).
- **NamusKitNostr:** `HTTPAuthorization`, a NIP-98 credential for one HTTP request, with a middleware that signs each
  attempt afresh (826e5f55f, 80baca6bc).
- **NamusKitNostr:** `RelayService`, the seam readers and writers take, which `RelayPool` conforms to, with
  `connectedRelays()` and `relaysTakingEvents()`, the relays an event can go to now; and `InMemoryRelay`, a relay in
  memory behind it for tests and previews. It checks IDs and signatures, keeps and answers as NIP-01, NIP-09 and NIP-40
  say, gives each filter at most `maximumLimit` stored events (500 by default), checks deletions as an operator might
  (`DeletionRules`, on by default), and answers with the reasons its policy gives (09068c71d, 8413c5165, e9e0df168,
  2302fb616, d322d6834).
- **NamusKitSync:** `Outbox.Item.replacementKey`. An item added with one takes the place of the items queued for the
  same destination with that key that no transport has accepted yet, so an edit made offline goes instead of the version
  it edits, even after a relaunch and with the outbox full; one already being sent finishes first (cd55e59d9, f21ed0c93,
  f7fe8460b, 9eac5942e).
- **NamusKitMessaging:** a conversation about a subject. With `ConversationFiling.perSubject`, an app keeps a separate
  conversation with a person for each thing they talk about, such as an item, an order or a booking, under
  `Conversation.ID.about(_:with:)`. By default every message from a person still goes into their one conversation.
  Accepting a request accepts that person in all their conversations, and a person once accepted stays accepted when
  they write about something new (b1f302ca7, 376c6edfa).
- **NamusKitMessaging:** a message can carry one part the app defines, such as an offer or a shared item. Its text is
  the fallback an app that can't show the part shows; an edit can replace the part, and deleting the message clears it
  (37037cadf).
- **NamusKitMessaging:** `Message.Offer`, one step of an offer in a conversation (make, counter, accept, decline or
  withdraw) with its amount, currency, the subject it's about and when it lapses; every step of one offer carries the
  offer's ID. It travels as the kit's own kind of part (`Message.Offer.part(kind:)`, `Message.Offer(_:kind:)`), which
  other apps built on the kits read, and an app that can't shows the message's text. Neither side can edit an offer step
  once it's sent: it's answered or withdrawn instead (3abf0b498, f5d08c8de, 50a69306b).
- **NamusKitMedia:** `PhotoHost`, a seam to publish prepared photos through a host the app chooses (`HostedPhoto`), with
  `InMemoryPhotoHost` for tests and previews. Every host refuses, before any work, a photo that still holds its place or
  camera data (`checkPublishable(_:)`), and a prepared photo says which metadata it kept (`PreparedPhoto.metadata`)
  (d093c3f4a, f19b94a19, 109dd09fe, 191711b13).
- **NamusKitMediaNostr,** a new kit: `BlossomPhotoHost`, NamusKitMedia's photo host on Blossom servers through
  NamusKitNostr's `BlossomClient`. Each photo and its thumbnail go after the server agrees to take them (BUD-06), even
  to a server that already keeps the file, signed by the app's signer and checked against their bytes, so each copy is
  its signer's to take down: when two people publish the same photo, each takes down only their own. Copies can go to
  more servers (BUD-04), a takedown removes the photo from every server, and the servers' answers map onto
  NamusKitMedia's host errors (f562856ec, 9b19bf2be).
- **NamusKitNotifications:** mute a conversation for 8 hours, 1 week or always, or mute a person, which covers every
  conversation with them (`MuteList`, `MuteLength`; 717879fdf).
- **NamusKitNotifications:** `PushRelayClient`, a client for an app's own push relay: each request is sealed to the
  relay's pinned key (`PushServerKey`) in a format that hides its size, and an answer counts only when it's sealed for
  that very request (`PushRelayConfiguration`) (10462c173, 2018c5bf6).
- **NamusKitNotifications:** push passes, which let the people an app chooses wake the device. `PushPassBook` gives each
  person a sealed pass for the kinds of push they may send (`PushPass`, `PushClasses`, `PassAudience`, `PassPolicy`),
  makes it again before it lapses and whenever the device's push tokens or the relay's key change, revokes a person's
  passes, the ones they already hold included, and asks the relay to deny the passes of the 64 people the app blocked
  most recently (`setBlocked(_:)`). `PushSender` wakes a person's device with the pass they gave, and sends nothing the
  pass doesn't allow (`PushTemplate`). A data wipe takes the device off the relay before it erases anything, and no pass
  made before a revocation or a wipe wakes the device after it, even one made while the device's clock ran fast
  (56c99a867, fdc9ca643, f19072e5e, 1914cb116, c5bdddca6).
- **NamusKitNotifications:** a public pass, for people the device doesn't know:
  `PushPassBook.pass(for: .everyone, classes:boundTo:)` makes at most one per install. It carries the alert token but no
  VoIP token, so it never rings, with the app's ID (`PushRelayConfiguration.appID`) and the key it's bound to; each push
  through it carries a 32-byte proof of a write to that key (`PushSender.wake(_:as:hint:collapseID:requestID:proof:)`),
  and one with a proof of any other size never leaves the device (`NotSentReason.invalidProof`). Revoking `.everyone`
  revokes every copy (a09ef4c24, 523b55366, 70b5ae637, a4490f978).
- **NamusKitPlaces:** `Geohash.chain(lengths:)`, a cell and the cells it's in at the lengths given, coarsest first;
  `Geohash.cells(covering:length:limit:)`, the cells of one length that cover an area, at most `maximumCoveringCells`
  unless it's given a limit; and a cell's `halfDiagonal` (030a65065, ee44d114f).
- **NamusKitPlaces:** posts filed in an area and found again, for any feed tied to a place. An `AreaPost` is filed under
  an `AreaScope` (one cell and the cells it's in, coarsest first) and read for an `AreaCover` (the cells a reader asks
  for, made from the cell the reader is in, so a server learns no more than that cell) with an `AreaPostQuery`, through
  `AreaPostService`, a seam neutral of any backend, whose adapters map their failures onto `AreaPostError`, with
  `InMemoryAreaPostService` for tests and previews. A replaceable post's writes take effect in the order they're made,
  however soon one follows another, such as an edit made in the second the post went up, the post published again in the
  second it was withdrawn, or a withdrawal right after an edit. A withdrawal the backend has made while copies
  elsewhere, such as a mirror's, may take it only later throws `AreaPostError.copiesPending`, so what follows it can go
  ahead; sent again with its key, it reaches only those copies, so a version published since stays. `AreaFeed` shows the
  live posts of an area over any such service: it moves through loading, live, connecting and unavailable without the
  posts ever disappearing, reads again after a growing wait, drops posts as they expire, follows a move to another area,
  and loads older posts a page at a time (`AreaFeedState`). The article "Area posts" sets it up (31da7d0e7, d288d566b,
  5b8abbff9, 0ad5d84d5, c328d4b12, 4e41ad6b2, dba2a3e2d, 2b742aa7d, 10826e05a).
- **NamusKitPlacesNostr,** a new kit: NamusKitPlaces' area posts over Nostr relays, for any feed tied to a place. A
  feed's codec writes its own body (`AreaEventCodec`), and `AreaEventMapping` writes and reads back the rest: the
  scope's chain of geohash cells, topics, labels (NIP-32) under the app's own namespace, so a search by label finds no
  other app's posts, a replaceable post's address and its expiry (NIP-40), with a read's filters split to a relay's
  published limit on values. `NostrAreaPostService` publishes through NamusKitNostr's transport, with one signer or one
  for each cell (`AreaSigning`), copies posts to mirror relays, and reads live updates and pages. It dates a replaceable
  post's writes so they take effect in the order it makes them, an edit in the second of the version before it and a
  write a relay asked to be mined for proof of work among them; it keeps those dates in memory, so after a relaunch it
  dates by the clock again. It keeps where each post went, so withdrawing a post reaches every relay it went to that the
  pool still has, and, when the configuration names its relays, those the pool makes through its `makeRelay`, even after
  a relaunch. While a relay that took a post may take its deletion later, as when the pool pauses writes to it or rests
  it, or the relay fails or rate-limits it, the withdrawal throws `AreaPostError.copiesPending`, never a rate limit, as
  the configured relays have the deletion; sent again, after a relaunch too, it sends the deletion it kept to the relays
  still to take it and no other, so a version published at the address since stays, and the pool makes those it has
  dropped since through `makeRelay`, whatever the configuration names. The record of where posts went keeps no place
  when one signer signs every post, and only the cell a post was signed for when each cell has its own.
  `AreaWatchRegistrar` registers a saved search with a matcher beside the relay, so the search alerts while the app is
  closed: it sends only what the matcher's filter needs, the cells, topics, labels with their namespace, and kinds it
  watches, with the quiet period, the sealed push pass and the watch's end, signed with a NIP-98 credential, and the
  matcher keeps the watch under its owner's key. The matcher also sees the device's network address, unless the
  registrar's `route:` is a private one. The article "Area posts over Nostr" sets it up (b200fd6af, 34d9bc7b9,
  3850febb7, 17e7d1977, 3cf13305f, fdf32581d, fb71612e6, ef9b2c04f, 183406c36, 20c78705f, ad9f6035d, d4dfc6b87,
  56a376f3e, a66c6a9da, 194bb6386, ae63a6e3c).
- **NamusKitListings,** a new kit for any marketplace's listings, such as things for sale, homes to rent, jobs and
  services, with no interface, no words and no backend of its own:
  - values for listings, prices, photos, localities, placements (a paid one always marks the listing as an ad),
    moderators' decisions, allowances, packages, saved listings, saved searches, drafts and pending changes, with
    identifiers checked where they come in and Core's `PersonID` for people (696d4f178);
  - a listing's life under a lifecycle the app can change, with expiry applied as time passes, the owner's moves at any
    moment, and an appeal only while one is open (4458531ef);
  - category trees checked whole before use, and schemas that check a listing's attributes, giving each problem typed
    and in a fixed order (8823426c9, 2327ab1ee);
  - offers under the marketplace's rules (an answer window, the most rounds, open offers per buyer, negotiable prices
    only), applied the same way wherever a step comes from, with a tolerance for phones' clocks, 5 minutes by default,
    that both sides apply (7a53c8c15, 74646c642);
  - `AllowanceLedger`, which says which allowance a listing or a placement would use; `ListingQuery`'s normalising and
    equivalence; and `Listing.Reference`, a listing a message carries as a typed part (a895bf7ef, abdcc6d8a, 081f8cab1);
  - `ListingService`, a seam neutral of any backend, with `InMemoryListingService` for tests and previews (6f783e2e2,
    41380b7ed);
  - `ListingCenter`, which keeps the catalogue and the person's listings, drafts, offers, saved listings, saved searches
    and allowances on the device across launches. It sends each change once through an outbox, in order and retried
    until it's done, and shows one the backend can't take yet as waiting; uploads each photo as it's added, so posting
    waits only for photos still uploading, and deletes the upload of a photo removed or a draft discarded; works out
    offers from the steps a conversation carries; ends offers, listings and sponsored placements on time; reads the
    allowances again after a listing is posted or renewed; keeps saved listings and saved searches on the phone when the
    marketplace keeps none, showing a saved listing that has gone as unavailable until it's unsaved; tells the app about
    new matches for saved searches with alerts when it refreshes in the background, as they come (with a 15-minute quiet
    period), daily or weekly, and never twice for one listing; and removes every draft, photo, cached list and change
    waiting to be sent when the app's data is erased, keeping nothing from before the wipe that arrives afterwards
    (eb650e5ff, e47cd9e04, e64486a6b, 0fd9a840c, 6d59f75ce, 5061e8d9f, d0ea17a59, 9e32b30ce, 318444f98);
  - `AreaListingService`, a marketplace's listings kept as posts filed in areas over any NamusKitPlaces
    `AreaPostService`, such as one on relays, with no server of its own: search by area, category and price, and by a
    region, read by the cells listings are filed in when it has such cells, and otherwise everywhere and checked on the
    device against each listing's region code, unless the service is told its listings keep none
    (`listingsCarryRegionCodes: false`), when such a search is `ListingsError.unsupported`; post, edit, pause, resume,
    mark sold, close, renew and delete; and a person sees all their own listings, those in review, paused, closed or
    expired included, and a sold one after its post expires. A listing gives only the centre of its neighbourhood-sized
    cell, about 1.2 by 0.6 km, so the seller's exact place stays on the device. Each photo is prepared on the device
    before it's published (resized, re-encoded and stripped of location and camera data, with a thumbnail) and leaves
    the photo host once the area serves no version that shows it; erasing the app's data erases the device's record of
    what it posted (`AreaListingService.Policy`; f6bbe7224, 24167b659, f59ab4fa2, afa04ca26, db7e2ea06, af0b3502f);
  - `SavedListingsSync`, which keeps saved listings in step with the person's other devices when the backend keeps a
    private synced list, and on the device otherwise (54bf21dea);
  - `ListingIndexing`, for backends that narrow searches by exact values: a listing's category topics, its price's band
    labels from the catalogue, or standard bands, in the marketplace's currency, and the cells a search reads
    (`cover(of:)`) (d33c8a8d2, 33add0272);
  - `Listing.Photo.thumbnailURL`, the address of a photo's smaller copy for grids and lists, kept when the listing is
    posted and removed with the photo (3f33c0977);
  - `ListingQuery.matches(_:in:currencyCode:locale:areaTolerance:)`, the one matcher of a query's fields (89506d482);
  - `SavedSearchSchedule.interval(for:)`, the least time between two alerts of a saved search (a6495e3f2);
  - a Getting Started article on the protected store, refreshing, photos, packages bought in the app, saved-search
    alerts, an HTTP adapter with its error table, and a marketplace on Nostr relays (1cfcbe685, 440d637c5, 28aa0204a).
- **NamusKitListingsNostr,** a new kit: the Listings kit's service over Nostr relays, with photos on Blossom hosts,
  composed from the kits' generic parts, NamusKitListings' `AreaListingService` over NamusKitPlacesNostr's area posts,
  with NamusKitMediaNostr's photo host:
  - a listing is a NIP-99 addressable event (`ListingEventCodec`, `ListingEventFormat`), checked before it's signed
    against the limits the app's relay publishes, or 32 KiB when it publishes none: details too long are a problem with
    the details, too many photos one with the photos. It's filed under its category, its place's geohash cells and its
    price's bands in the marketplace's currency, and copied to the public relays the app names once the app's relay has
    it. Of two versions the service makes, the later wins, however soon it follows the other; it keeps their dates in
    memory, so its first version after a relaunch, or one made on another device, is dated by the clock alone
    (e04969d8d, 7af7369c1, ae20f17ff, 13f1334b6);
  - the relays' answers map onto `ListingsError`: `duplicate:` is done, `rate-limited:` a retry, `restricted:` held or
    refused, a refusal that names a tag a problem with the field of the listing that carries it, and an `error:` answer,
    or one with no code, no connection (ba5be16ef);
  - a sale republishes the listing as sold until its sold lifetime ends. A deletion (NIP-09) names the listing's address
    and kind and goes to the app's relay and every relay a version of it went to, those the app has since dropped too
    when its pool was made with `makeRelay`; once the app's relay has taken it, the listing's photos leave the photo
    host, unless another of the person's listings shows them. While a relay it went to, such as a mirror, may still take
    it when it's sent again, the delete stands, as the app's relay has it, and fails as
    `ListingsError.serverUnavailable`, so the centre's outbox sends that change alone again, with the same deletion,
    until that relay has it (29668c35b, c0f5b9a00, 88cfdc364);
  - searches by area ask for the geohash cells that cover it, and prices match in the marketplace's currency on the
    phone. People are named through the app's `PersonKeys` (a key's npub by default), and `NostrListingService.owner` is
    the person the service posts as, for the app's `ListingCenter`, which can share the service's store (4771e6745);
  - moderators' NIP-32 labels become decisions, saved listings sync between the person's devices as a private NIP-51
    list only their key can read, and `ListingShareLink` is a listing's naddr, which still opens it after its owner
    edits it, with the app relay's hint, wss relays only (aea9a81a3);
  - `SavedSearchRelayAlerts` registers each saved search that alerts with a matcher beside the relay, through
    NamusKitPlacesNostr's `AreaWatchRegistrar`, so it alerts while the app is closed: it renews them, tries again after
    a failure, keeps what it registered across launches, and withdraws them in a data wipe. A watch carries the search's
    cells, category, price bands and how often it may alert, never its point, name, words, attributes or exact prices. A
    search of everywhere, or of a region whose code isn't a cell listings are filed in, isn't watched (a7a730851,
    a6495e3f2, fd43ac957, 1c8b85b25, 33add0272);
  - the articles "Listings over Nostr" and "The relay's side" set the marketplace up and say what its relay does
    (623d860e9, e470764ca).
- **NamusKitModeration,** a new kit for reporting and moderation in any app, with no backend and no screens of its own:
  - what a person reports, a `ReportSubject` (a person, an item, a message, or a photo or video, by its `ContentID`),
    and the `Report`, which names a reason from the operator's catalogue, with the person's words, answers and
    `Evidence`, bounded by `Report.Limits`; a report for an anonymous reason (`Report.isAnonymous`) carries no way to
    reach its reporter (67e729b7d, 3616bebee, b8b0f0d4f);
  - `ReportTicket`, whose number, such as R-7K2M-9QXD-4HTA, the device works out from the report before it's sent, as
    the operator does, and which the operator's updates move through its states to a `ModerationDecision` and its
    appeal; a ticket's record digest holds only what every transport carries (75fe553d3, 2b7e40cd1, af2c7a3b4);
  - `ReportCatalogue`, the operator's reasons, what each asks of the person and the `ResponseClock` its reports run on,
    read strictly from one document in the person's language, kept in their script, or else in their next language, and
    checked against its limits and the reasons the app requires (3616bebee, 30ca4717f, e36e450d8);
  - `ReportDesk`, which files a report as a ticket with its number at once, refuses one that lacks the details its
    reason asks for, sends it through an outbox of its own when the operator can be reached, at once when the app says
    the network is back (`retry()`), follows the operator's acknowledgement, decision and appeal in the order of their
    dates, and keeps closed tickets for 90 days; a data wipe removes the reports and tickets, and a report still waiting
    is never sent. `ReportService` is the seam to an operator, with `InMemoryReportService` for tests and previews
    (027271eff, f635c14d0);
  - `ContentLabel`, `ContentWarning` and `DenyList`, what an operator says about content; and `TextScreen`, which finds
    contact details, links, listed words, ID or card numbers that pass their checksum, and reserved names, in any
    script, from one JSON document a relay reads too, in time that grows only with the text (f9834ace9, 8d1e9bfa0,
    d22679db3, cf1f7976e);
  - `BlockList`, the app's one list of the people, words, topics and items a person blocks, kept in a `BlockListStore`
    (`FileBlockListStore`, `InMemoryBlockListStore`) and merged with their other devices' copies, so an unblock holds;
    its `Reader` answers at once, in an app extension too. A damaged file reads as empty and the next save replaces it,
    an entry an update can't read is dropped alone, and a wipe made while the list starts is never undone (7337ad214);
  - `VisibilityPolicy`, which shows, warns about or hides each subject an app may show, from the person's blocks, the
    operator's deny list and labels, and warnings (`ContentVisibility`), a blocked word or phrase hidden however it's
    typed, spaced or broken across lines (37ad234db);
  - articles on filing a report, report records, data formats, the text screen's format and blocking (525f2fdf2,
    b499a3965, c38b74bf1, 37120fea3).
- **NamusKitModerationNostr,** a new kit: NamusKitModeration over Nostr relays, with the operator's keys, relays and
  namespace the app's configuration:
  - `CatalogueSource` reads the operator's report catalogue from the document its keys sign (NIP-78), in the person's
    languages, keeping the newest valid copy for when no relay answers, and the report key it announces (6f8019779,
    07cfea081);
  - `NostrReportService`, the `ReportService` over Nostr, sends each report as a NIP-56 report: privately by default,
    sealed and gift-wrapped (NIP-59) to the operator's report key on its relay alone, with a report for an anonymous
    reason under a one-time key, never the person's own, even when the catalogue changes before it goes or it's sent
    again; or publicly, when the app chooses (`Delivery`). A report on a listing's photo names the listing and where the
    photo is kept, a report the pool holds back during a write pause is `ModerationError.rateLimited(retryAfter:)` for
    the time left on the pause, and a data wipe removes the one-time keys (9d1e19292, eec56d193, 7b6accc54, dbedd9e09,
    86066b0df);
  - `TicketUpdateCoding` reads and writes the operator's word on a ticket as a NIP-17 private chat message (58b4d6dc0);
  - `OperatorFeed` follows the operator's labels (NIP-32) in one subscription: its removals join a deny list kept across
    launches and read page by page after a long time offline, and its labels on what the app shows become
    `ContentLabel`s; a data wipe removes them, with the kept catalogue, and stops following (25f7013d7, 183d1798d);
  - `NostrBlockListStore` keeps the block list in the person's mute list (NIP-51, kind 10000), private by default, so
    their other devices and Nostr apps block the same people, words, topics and notes. A change waits until every relay
    has sent its copy, a resting one too, and goes out built on the newest; one saved while the pool pauses writes goes
    with the first save after the pause; items with no Nostr name stay on the device; and a list sealed in a form the
    kit can't open is never written over until the person agrees (`discardUnreadableItems()`) (b8a77e3b5, ca07e46cf,
    762c66757, 4832eb938);
  - the articles "Getting started" and "Reports over Nostr" (1f60d81a9, 45050c0d1).
- **NamusKitTrust,** a new kit for how far to trust a person, with no backend and no screens of its own. A
  `VerificationMark` says what an issuer checked about a person, never more; `TrustSignals` are what one of the app's
  sources knows of them; a `TrustPolicy` weighs them into a `TrustAssessment` (the person using the app, an operator,
  someone they know, someone checked or a stranger, the marks that count, and whether the account is new), with only the
  operators' own keys and marks from issuers the app trusts counting; and a `TrustGraph` gives how far one person is
  from another, and the contacts they share. `TrustBook` asks every `TrustSource`, such as a `ClosureTrustSource`, about
  the people a screen shows at once, keeps the merged answers for an hour, leaves out a source that throws, such as
  `TrustError.unavailable`, or takes over 5 seconds, shows a renewed mark once, and forgets everything in a data wipe
  (66e00a06e, 168d9b212, 0b11892cd, 12d1930ac, 63b4f69c3).
- **NamusKitContacts:** `ContactStore.ownIdentity`, the public half of the store's identity, readable at once from any
  thread (e17554176).
- **NamusKitUI:** `NumberFormat`, one format for every number the kit writes or reads out: plain numbers, years, money,
  percentages, lengths, areas, and the app's own unit after the number (48 MP). Years are whole and never grouped (2015,
  not 2,015); a range of years with no step moves a year at a time with VoiceOver and the arrow keys. Its writer,
  `NumberFormat.Style`, is public, and its spoken form reads units in full, such as 1,200 square feet (1b441ae5b).
- **NamusKitUI:** `Pricing`, one price or a range from a lowest to a highest, once or per hour, day, week, month or
  year. `PriceText(_:emphasis:)` draws it in the person's locale and digits, such as "₹500 – ₹800" or "₹15,000/month",
  and VoiceOver reads it in words (f92c4b004, cbc236a26).
- **NamusKitUI:** `FormFieldTokens.affixTextRole`, the text role of a symbol, unit or code beside a field's typed digits
  (e74b6e986).
- **NamusKitUI:** `FormField(_:value:format:)`, for a number, an amount of money or a measure: it uses the number pad,
  groups digits the locale's way, shows the currency symbol or unit beside the digits, clears text that holds no number
  when the person leaves it, and VoiceOver reads the unit's name after the label (39915b4be, bcd43b81a).
- **NamusKitUI:** `LabelledInput`, the frame that lays out an input that isn't typed, such as chips, a choice list, a
  slider, a date or a rating, as a `FormField` is: label, required mark, error or help, and what VoiceOver reads.
  `ChipGroup`, `ChoiceGroup` and `RangeSlider` draw no title under `labelsHidden()` (a3a222f64).
- **NamusKitUI:** address forms name each standard part themselves: Full name, Phone number, Address line 1 and 2,
  Locality, Landmark, City, Region, Postal code and Delivery instructions. An app's own words still replace any of them
  (41dc0f135).
- **NamusKitUI:** `FilterBar` takes quick filter chips (`quickFacets`, `onShowFacet`): each shows its facet, or the
  choice made in it, and opens that one facet. A chosen price range or rating shows its value on its token, such as
  500 – 2,000 or 4 and up, in place of the facet's name, and a rating's chip and token show a star before it (dedf9e092,
  55f1ece5f).
- **NamusKitUI:** `PhoneField` can show a fixed calling code that isn't a button, for an app in one country;
  `onChooseCode` is optional (5dba5efdb).
- **NamusKitUI:** `SearchField`'s button form can rotate its prompts, with the same cross-fade as the field (db322dfca).
- **NamusKitUI:** in an allowance's last week, the line under `QuotaMeter` counts the days, "Renews in 5 days", between
  the date it shows before that and the clock on the last day (356509878).
- **NamusKitUI:** the slot that adds photos shows how many more fit, such as "12 left", and VoiceOver reads it
  (efb17e767).
- **NamusKitUI:** a progress ring for screens in a tone's colour, `.ring(onFill:)`: its arc and labels take the colour
  that reads on that fill, over a faint track (7d69060d6).
- **NamusKitUI:** conversation rows can name what a conversation is about, with a title, a photo and a price
  (`ThreadSummary.Subject`): the photo shows with the person's avatar on its corner, which keeps its presence dot; the
  title is cut short before the price, which wraps inside the row when it's too wide for its line; VoiceOver reads the
  price after the title, and offers Try Again if the photo fails to load (1886b05b1, 3cedadb34).
- **NamusKitUI:** what was checked about a person, and one status such as "Top rated", show after their name in
  conversation rows and conversation titles. Each kind shows once, and on a narrow line the status's words give way
  first (6c3225348).
- **NamusKitUI:** conversation rows take the app's own menu items, such as Report, shown after the row's actions and
  offered to VoiceOver (1886b05b1).
- **NamusKitUI:** `ReportForm.Reason(id:title:requiresDetails:)`, so only the reasons that ask for details need them,
  and `reportSheet(isPresented:title:question:reasons:report:)` and `reportSheet(item:title:question:reasons:report:)`,
  the kit's one way to show a report form in a sheet: on the kit's sheet surface, and not closed while a report sends
  (666159673, 0751b4638).
- **NamusKitUI:** `OverflowMenu`, an ellipsis button that opens an app's menu of more actions, named "More Actions" by
  default (8a92dac47).
- **NamusKitUI:** `StepFlowTemplate` takes `focus:` and `problems:`. Trying to go on from a step with fields in error
  shows what to fix and takes people to the first such field (VoiceOver to the summary), and `StepFlowProxy.finish(_:)`
  runs the last action only when the step allows it (c4e862f29).
- **NamusKitUI:** stories play on by themselves. Each item shows for its `Story.Item.duration` (5 seconds by default, or
  a video's length) while its bar fills, then the next one shows, and each person's items slide in from the side the
  viewer moves towards. A finger held down, a reply being typed, VoiceOver, Switch Control, Reduce Motion or the app not
  being in front keeps it still, and `StoryViewer(isWaiting:)` holds an item that can't play yet, such as a buffering
  video (dc0ba6dc4, 4a146ea75).
- **NamusKitUI:** `CaptureMode` (photo, video), `CaptureControls(mode:)` with a Photo and Video choice under the
  shutter, and `ShutterButton(mode:)`: in video mode a tap starts a video and the next tap stops it (106b6b851,
  344c9cf2a, 86e8433fa).
- **NamusKitUI:** `previewMenu(isPresented:actions:)` and
  `previewMenu(isPresented:actions:reactions:reaction:onMoreReactions:)`: a long press opens a menu over a held item.
  The screen dims, the item lifts where it is (moving or shrinking only to fit), quick reactions show above it and the
  actions below it and below any reactions it shows, lined up with the item's own edge. A tap outside, Escape or
  VoiceOver's escape closes it, and a chosen action runs once the menu has gone (a0dd98355, 11c88be5d, c6038a8a3,
  1a6ec5430).
- **NamusKitUI:** `Theme.Opacities.backdropDimming`, the theme's dim behind anything laid over the screen, such as a
  held item's menu: 40% by default (e591ecaa4).
- **NamusKitUI:** an offer card for conversations, `OfferCard` with `OfferSummary`: the amount offered or countered and
  where the offer stands (waiting for a reply, countered, accepted, declined, withdrawn or expired), with Accept,
  Counter and Decline on the other person's open offer and Withdraw on your own. The buttons stack at the largest text
  sizes; VoiceOver reads the card as one group, such as "Offer, 4,500 rupees, waiting for a reply", with each answer its
  own button; and the log gets the answers chosen and the states shown, never the amount or what it's for.
  `OfferCardTokens` set the space between its parts, and `OfferSummary.fallbackText(for:price:locale:)` gives each
  step's plain text for phones that can't show the card, such as "Offered ₹4,500" or "Declined the offer" (e76aadf3a,
  a9bf3512f, 2ca2b9fed, b4f228c4e).
- **NamusKitUI:** `offerEntry`, a sheet to enter an amount to offer or counter. It refuses no amount or zero with a
  message under the field, stays open while the offer sends, closes once it went, shows a failure to try again, and
  never writes the amount to the log (2cc2fa1bd).
- **NamusKitUI:** the words added in this release are in Hindi, Tamil and Telugu as well as English: prices per period
  and renewal lines, the camera's Photo and Video modes, an address form's field names, and the offer card's and offer
  sheet's words (bfbd930b3, 1a627939c, b59f075fe, 435f316d4).
- **NamusKitChatUI:** a message can carry a typed part the app defines, such as an offer: `MessageItem.part` exposes it,
  `ConversationModel.send(_:text:)` sends it with its fallback words, and a message with a part offers no Edit
  (4310611b9).
- **NamusKitChatUI:** offers in a conversation about a thing. People make an offer and accept, counter, decline or
  withdraw it on a card that shows whose turn it is and when it was accepted, declined, withdrawn or expired
  (`MessageRecord.Offer`, `OfferProgress`, `ConversationModel.makeOffer` and `respond`, and an offer policy the app can
  narrow). An offer that runs out shows as expired while the chat is open and can't be accepted any more. A card takes
  one answer at a time, and `makeOffer` and `respond` hand back the failure they leave, so a counter sheet stays open on
  a refused or failed counter. A counter can lapse at its own time (`respond`'s `expirationDate:`), and an answer never
  goes as a reply, leaving a reply the person started in the composer. A step that failed to send doesn't count: with
  one person, its card comes back and it's answered again from there, never resent; in a group, a step that reached
  someone counts, and Try Again sends it to the members it missed. An offer step offers no Delete for everyone, since
  withdrawing ends an offer (ca7d695e3, a0faab49c, 9cad89cdd, 08fcb1609, d24dcbeb3, 015339a7e).
- **NamusKitChatUI:** `ConversationError.notOpen`, left by a send while the conversation isn't open (ca7d695e3).
- **NamusKitChatUI:** its documentation's "Your own backend" section, a conversation service over an app's own server in
  the app's own identifiers, and the article "A conversation about a thing" (c09d669e8, 5c4fae257, c498e738b).
- **NamusKitChatsUI:** an app chooses which of the kit's filters the inbox bar offers (`InboxPolicy.standardFilters`)
  and adds filters of its own, shown between the kit's filters and the person's folders (`InboxModel.customFilters`)
  (8454cde29, 08a42d6d7).
- **NamusKitChatsUI:** mute a chat for 8 hours, 1 week or always, or a person across all their chats. A muted chat shows
  as muted, offers Unmute, and stops being muted by itself when a timed mute ends. Muted chats, whether muted on their
  own or through their person, leave the unread total and the badge but keep their own unread count; a reply to you in a
  muted group still counts (c883f99b8).
- **NamusKitChatMessaging,** a new kit that puts NamusKitMessaging behind the two chat screen kits, so neither imports a
  backend: `MessengerConversationService`, a conversation screen's service over the messenger and its store;
  `MessengerInbox`, an inbox over the same store, named from the contacts and the groups' members, renamed as members
  join or leave while it's open, and naming a group that starts while it's open by its members at once, with mutes in
  NamusKitNotifications' `MuteList`, where a person's mute covers their chats about a subject but never a group they're
  in; and `MessageIndexer`, which keeps NamusKitSearch's index in step with the store. A step of an offer, in the
  messenger's offer kind or the app's own, which the app names once on the messenger, shows as an offer in the
  conversation and the inbox, and one in a newer format shows as its text (a9a7cdfcb, e03a1c760).
- **NamusKitListingsUI,** a new kit that shows listings with NamusKitUI's parts and draws no views of its own: listings
  as cards, filter facets, facts, quotas, request bars and chat rows; the posting form's model, which saves drafts by
  itself, shows each photo's upload with Try Again on one that failed, puts a removed photo back when Undo is tapped and
  lets the removal go when the person leaves the form while Undo still shows, and shows a field's error only after the
  person leaves the field or tries to post; `SavedListingsModel`, behind the cards' hearts, which fill at once and go
  back with a short note when a save fails or the saved list is full; `ListingWords`, default words for listing states,
  the owner's moves, field names and problems, report reasons, saved-search alert frequencies and price periods, in
  English, Hindi, Tamil and Telugu, which an app replaces group by group; and a chat about a listing: one thread for
  each person and listing (`ListingSubjectForm`), the listing on top with Sold or its other state, Mark as Sold from the
  card's menu even offline (`ListingConversationActions`), and offers that follow the listing's rules for rounds, prices
  that take no offers and the answer window (`ListingOfferPolicy`). Recipes cover the posting form in steps, a field for
  each kind of attribute, saved hearts and chats about listings (2733090e6, 444144d65, cb26bae60, ee13567a1, 02341595c,
  c080380eb, f629d8058, eb31d6f6e, 331b3910c, 3c10a3912, 980f302fc, 242c49636, ac202628c, 767340f2e, d644ab0db,
  b855a322e, 1cfcbe685, d918d02a0).
- **NamusKitModerationUI,** a new kit that wires NamusKitModeration's reports and decisions to NamusKitUI's views, with
  no look and no words of its own: `ReportFiling` gives the report sheet the operator's reasons for a kind of subject,
  the pinned ones first and already in the person's language (`ReportForm.Reason(_:)`), and files what the person chose
  through the desk, handing back the ticket with its number; and `contentGate(_:)` draws content only where the
  visibility policy shows it as it is. Its documentation covers reporting a person, a listing or a message through one
  sheet, and hiding what the policy hides (e50ad2e31).
- **NamusKitTrustUI,** a new kit that shows NamusKitTrust's assessments with NamusKitUI's marks, with no look and no
  words of its own: `TrustAssessment.verificationKinds(systemImage:)` gives the badges after a person's name (a phone
  number, an email address, an identity, a business, a photo or a purchase), each kind once and in one order, and
  `TrustAssessment.highlight` the one status after it, a `TrustHighlight`: official for an operator, or a new account,
  shown in the app's words through `Highlight(_:official:newAccount:)` (ef2d33754).
- **NamusKitTesting:** `FakeSigner`, a signer for tests that waits on the test's clock, refuses, times out or answers
  wrongly, records what it's asked, and signs the same on every run; and `FakeAppAttest`, which plays App Attest and
  scripts its failures for each kind of call (`fail(_:with:)`) (79e83ffeb, 7e8da37c8, e89cf25a7).
- **NamusKitCoreTesting:** `settle(isolation:)`, the settle window the kits' own tests wait out before checking that
  something didn't happen: it lets other work run for 10,000 turns of the caller's actor, without sleeping, and ends at
  once when the test is cancelled, such as by its suite's time limit (fb820b9d1).
- **NamusKitCoreTesting:** `RelayVectors.check(area:_:environment:filePath:)`, the one writer of the relay vectors: it
  checks the cases a kit's suite makes for one area against the committed file, naming those that differ, and writes the
  file only in a run that sets `NAMUSKIT_WRITE_RELAY_VECTORS=1` (d18b22348).
- **NamusKitUITesting:** views drawn off screen on iOS the way the system draws them, in a window, so the kits'
  drawing tests run on an iPhone simulator (3a56c08e6, 48e3d71a4, 4fe44be4c, 8d084b502).
- **NamusKitUIGallery:** samples of offer cards in every state and in a bubble, the offer entry sheet, thread rows about
  a subject, the marks after a person's name, the preview menu, provider verifications, capture modes, an address form's
  labels, money, area and year fields, labelled inputs, products and deals priced by a range or per period, a ring on a
  fill, a phone field with a fixed calling code, an allowance renewing a month out or valid until its last day, and a
  photo grid with room for 20; a store page's tabs are underlined, with a line that slides to the chosen tab (2e882face,
  67e7b0e27, 56d2aa19d).
- **The relay module:** `relay/`, a new Go module (`github.com/noidme-git/NamusKit/relay`, Go 1.26) of parts for the
  services around a Nostr relay, for an operator to build their own programs from. Each part reads what it's given
  strictly and names no app: kinds, keys, limits and words are its configuration's. Its wire packages read Nostr's
  values as the kits write them: events checked by their BIP-340 signatures, with their tags, proof of work and expiry,
  and filters, with `Kind.IsValid` the module's one check of a kind's range (`nostr`); JSON read strictly, at most 128
  levels deep and with at most 16 refusals (`strict`); NIP-98 credentials (`httpauth`), relay information (`nip11`),
  classified listings (`nip99`), geohash cells (`geohash`) and a marketplace's catalogue (`catalogue`); and the kits'
  text fold and search tokens, which match NamusKitCore's case for case (`fold`). No package keeps state of its own:
  outside its tests, a layout test refuses a variable at a package's top level, so a refusal is a constant and what a
  program keeps comes in through its constructors. Its dependencies, and the notices a server built from it carries, are
  in THIRD-PARTY-NOTICES.md (2ea0a8110, 996c7e300, 2839aff67, 09eaa6050, 0e27406f0, 4a4a6f51a, bb987205d, 2d5ec9a75,
  f195d8a27, f30c3cda7).
- **The relay module:** keys and private mail for a relay's own roles. `seal` signs events in constant time (BIP-340),
  seals and opens NIP-44 version 2 payloads, and reads and writes NIP-19 links, through a `KeyHolder` that never lets a
  secret key out; `wrap` opens and makes NIP-59 gift wraps for one key, refusing what's beyond its stated limits; and
  `keyfile` reads each secret an instance file names, from a file of its own (7c0ba2a2e, 6480cb1a2, a5f6750bf,
  887838b4f).
- **The relay module:** a relay's write policy, a profile of rules its write-policy plugin runs for each event in order,
  the first refusal deciding (`policy`, `chain`, `profile`, `plugin`): the kinds a relay takes, the dates, sizes and
  tags of each kind, a required expiry, and deletions of the author's own only (`shape`); proof of work, the authors a
  kind takes, the ban list, and each network's and key's rate (`access`); caps on each author's live items, new items,
  edits and renewals, and holds for review of a new key's events, a key's first events and an area's (`quota`); a
  listing's cells, its photos on the app's blob servers, its category in the catalogue and its price, a price outside
  its category's band held for review, never refused (`listing`); and text screened for contact details and listed words
  with the kit's own text screen documents (`detect`). A refusal names its rule and field as the kits read them, and a
  post a moderator approved goes live as the relay imports it, unless a rule such as a ban made since refuses it
  (eb33e2c0d, 40a29723a, 1fc986adf, 2a831ee11, fc0423c69, 4f26f9201, cfe763f0f, 4968cb5b0, 8ca207d2a).
- **The relay module:** the store of the facts a relay's write policy counts (`policy/facts`), which its plugin opens as
  it starts and gives to its chain: when the relay first took an event by each key; every fact a quota records of an
  address, its slot's category, freed at its expiry, when it was first published, its newest version's date and ID, and
  its renewals; the tallies its rules count, such as a key's new items today and its first events; the events it holds
  for review, by ID, and whether a version of an address waits for review (`HeldAt`), a newer version replacing the
  older and each lapsing at its expiry, which a moderator's approval or rejection gives back byte for byte; and the ban
  list in force, as the relay's ban file changes. Each write is synced to a journal before it returns, so quotas and
  holds outlast a restart and a crash, and the journal is compacted to a snapshot of the facts, which leaves out the
  holds and tallies that have lapsed, so it grows with the facts rather than with the writes. While the disk refuses
  writes, the store answers from memory and its journal falls behind until a snapshot works: it tries one at the next
  write, then two writes on, then four, the wait doubling up to a bound, and a moderator's decision tries one at once.
  So once the disk takes writes again, the journal catches up at the next try that's due; until then, the writes made
  since it fell behind are in memory alone (c62bb4797, b61a2c897, 27404cbfc, 7200551a8, fc3754182, b6d7cb1e8, 332a8d057,
  4b89ae636, 5ef62d889, c997f7e76, 148e50ff9).
- **The relay module:** the `relay-policy` command, a relay's write-policy plugin made of one profile's rules. For each
  event the relay receives, it reads one JSON line on its input and writes one reply, deciding with the profile's rules
  on the facts it keeps in its `--state` folder, which one process uses at a time. A line it can't read gets a refusal
  in the profile's failure words, such as `error: the relay's write policy failed`, and the next line is answered as
  before; a request of a type other than `new` is refused the same way, or left unanswered when the profile says
  `"otherTypes": "silent"`. `--catalogue` is the one source of the catalogue in force: the catalogue and price rules
  check listings against it, with no file of their own, and a quota counts a listing in the category its topics name
  there. The catalogue in force never goes back to an older edition while the plugin runs: an older copy fails the
  build, the rules built with the newer keep answering, and one log line says why. Without `--catalogue`, a profile with
  a catalogue or price rule doesn't build, nor one with a quota that caps a key's live items in each category, an item's
  edits a day or its renewals. The plugin builds its rules again within a second of a change to the profile, a list file
  it names or the catalogue, as a request comes; a build that fails leaves the old rules answering and logs why, by the
  file's name and its faults' JSON paths, once for each state the files are in; and a hangup (SIGHUP) has it build them
  and read its ban file again at the next request, whether the files changed or not, and never ends it. It keeps no
  client's address: a request's network, an IPv6 /64 or an IPv4 address, is a keyed hash under a salt drawn at each
  start and never written, so a count kept for each network starts again with the plugin. Its log names no key, address
  or event: besides its builds, it writes a line each hour of the events it accepted, held and refused, by the rule that
  refused them, and of the requests it failed to decide on. `templates/policy/private-mailbox.json` is a profile to
  start from for a relay that keeps private messages: gift wraps (NIP-59) to one recipient, short-lived gift wraps,
  inbox relay lists (NIP-17) and deletions (NIP-09) that name no one else's address, with no proof of work and no rule
  on content; last, the clients on one network write 60 events at once, then 3 a second, so an event an earlier rule
  refuses spends none (c7b2c13bf, bf1cb742f, 2603ee6ee, 59ba3611c, 7ff20d9cc, 164e43c0d, 66cd5bd4c, a5b49d85f,
  1b0a27ee8, 7278ceaa6).
- **The relay module:** what runs beside a relay. A gate that decides, before a request reaches the relay, who may read
  and write which kinds, and what each network, connection, login and device may spend (`gate`, `gate/budget`), on token
  buckets (`ratelimit`); WebSocket connections on the standard library alone (`ws`); a follower that reads a relay's
  stored events and then those that arrive, for a service beside it such as a search index, carrying on after a restart
  (`follow`); search requests (NIP-50, `search/query`); counts written as one line an hour (`counts`); files, and values
  made from several files, kept current as an operator changes them, with `Describe`, through which the module logs a
  file's error without its path (`reload`); journals that outlast a crash (`journal`); and the local sockets a relay's
  moderation orders its services through (`control`) (a79c49219, e9d9499dc, 93be63d16, 7e8e5fbf4, 056b81c23, c26496d13,
  9a0e30897, 2a02041e2, e37e8400e, 8cdb2aca7).
- **The relay module:** a gate's budgets in its profile. The profile's `budget` section gives what each network,
  connection, login and device may spend, each limit by its name and each rate as a count and a period, read strictly
  with every fault at its path, so one file gives a gate's rules and its budgets; a class of writes is named by its
  kinds, each within NIP-01's range. Budgets per site, an IPv6 /48 or an IPv4 address, bound what all of a site's
  networks spend together on connections, reads and new keys, and are off by default. The profile's `words` word the
  budget's refusals as well as the rules', and with `"reasons": {"ruleRefs": false}` a refusal goes with its code and
  words alone, without its rule or a retry (18a37e97c, 349934366, d5a1a4deb, 78d99834f, 94a189c52, e23a7bf84,
  6de22214c).
- **The relay module:** published limits. A relay built from the module can publish its limits in its NIP-11
  information document (`nip11`): NIP-11's own, `default_limit` among them; `max_filters`, which an earlier NIP-11
  named; and two extensions a client reads in the same object, `max_filter_values` and `write_buckets`, all as
  NamusKitNostr's `RelayLimits` reads them. A value left at zero is left out, never guessed. A gate's budgets give the
  limitation they enforce (`Limits.Limitation`), so an app keeps to them instead of being refused (31b7bf292,
  943d2282f, 0c5830e42, df71864cf, bbd837461).
- **The relay module:** a search relay's documents and ranking. `search/doc` makes what an index keeps of a listing from
  its event, read through `nip99`: its words, as the keys a key function such as `fold`'s gives, in the five fields a
  ranking weighs (title, summary, content, location and attributes), beside its topics, cells, labels, price, status,
  expiry and published date, its `published_at`, never the `created_at` that each edit moves, and a `published_at` later
  than the version's `created_at` counts as none, so a date in the future gains a listing nothing, edit after edit. It
  keeps no photo and no other text, and skips an event of a kind it doesn't search, or a malformed listing, with a
  reason that names fields, never what they hold. `search/rank` scores what a query finds by BM25 over the weighted
  fields times a decay on the published date, so an edit never makes a listing newer, or puts the newest, the cheapest,
  the dearest or the nearest first; every order is total and the same on every run, nothing an author paid moves a
  result, and `Explain` gives every parameter a score uses as data, so an operator can publish how results are ranked.
  `templates/search/listings.json` is a listings search profile to start from: it hides sold listings from search,
  counts the title most, offers every order, and reads labels in the namespace of the catalogue it names. A listing's
  status rule and the label format each have one owner, `nip99`'s `ValidStatus` and `catalogue`'s `SplitLabel`, which
  search and the write policy share (aea17c33e, cc96ec0b5, 1b04e8357, aaa8b70b7, d58a9202b, fb18e5942, fef4a2ff0,
  a8c6f7383).
- **The relay module:** a search relay's index (`search/index`), which holds in memory the documents of the listings the
  relay follows and answers its queries: it finds the listings whose fields hold each of a query's words, and each
  phrase's words in a row within one field, in its area and category, with its labels and within its price range, gives
  them in the query's order (`search/rank`), and counts them, as NIP-45's COUNT asks. It holds each address's newest
  version, as NIP-01 orders them, and a sold listing stays hidden until a query asks for its status (`include:sold`). A
  listing leaves at its expiry (NIP-40), at its author's deletion (NIP-09), by ID or by address up to the deletion's
  date, never at another key's, and at an eviction the relay's moderation names. A tombstone keeps an older version or a
  deleted listing that arrives late from coming back, and past its limit the index forgets the oldest tombstone first, a
  deletion by ID costing one. An eviction is for good, at any version and date, for as long as the index lives, and
  outside its limits: it has no date, so it isn't a request to vanish (NIP-62), and what a ban that lapses or is lifted
  lets back in, the index takes only once it's rebuilt. Pages by cursor never repeat or skip a listing while the
  listings held stay the same, and a cursor marks its listing's place as that listing scores now, so a listing put or
  dropped between pages moves another across it only in relevance order, where it changes their order or the cursor's
  own listing went. Its `Limits`, each the operator's to give, with no default, bound the listings it holds, refusing
  one at a new address once it's full, the tombstones it keeps, and the postings one query may read, refusing a query
  past that cost before reading any; each search and count reports how many postings it read (8c09e510b, 4361419c4,
  dfc06c51c, fe200c814, afbf69467, 4d391753d, 9a2818f6d, 917a3df31, 9226923e1, 0d34f858f, 2bd8f1b7e, f9ec254f2,
  24ec5d552, f7a4c9f21, b2ad496dc, b49e95dec).
- **The relay module:** a blob server's parts. The checks an upload passes, refusing a JPEG or PNG that hides other data
  or keeps metadata (`blob`); Blossom authorizations (BUD-11), one that names several blobs included, and the uploads
  each key, network and everyone may make a day (`blobauth`, `blobauth/quota`); what becomes of each blob, kept until no
  post has named it for the time its policy sets however often anyone uploads it again, never deleted by a banned key,
  and passed to the moderators when a report or a safety check flags it (`bloblife`); the store that keeps blobs and
  sweeps those its rules let go, reading the relay's stored events through the relay's own scan (`blobstore`); and
  dropping a cache's copies of a blob the server stops serving (`purge`) (9fee86064, 3a404ff3e, d40f210de, 7122aa4aa,
  a955fe5c9, ddb3d1331, b1c49ffd5, ad2f5989f, afe1dfaa9).
- **The relay module:** the `blob-server` command, a blob server on the routes Blossom's BUDs give, for several apps at
  once: each request's host picks its namespace, with its own profile, store and quotas. It serves a blob's GET and HEAD
  with its stored type and `nosniff`; takes uploads from a key its authorization proves, within the quota, checking them
  against the namespace's rules a few at a time across the server once their bytes have arrived, so an upload that
  stalls holds up no other, refusing one cut short as the client's fault and a storage failure as the server's, and
  answers `HEAD /upload` with the same checks from what a request declares (BUD-06); takes a key off a blob it owns
  (`DELETE`), lists a key's own blobs, and, where the namespace's profile takes reports, hands reports of blobs to the
  moderators (BUD-09), paced by network before a report is read: by default 20 at once and one more every 3 minutes from
  each home's network, and 200 at once and one more every 18 seconds from each site's, which a profile can change. A
  namespace with a classifier serves a new blob only once it's found clean; one with a relay deletes the blobs its
  events no longer name, and may take uploads from the keys its relay knows alone (`relayKnown`), those with an event
  the relay accepted, for as long after it as the profile says. It reads the relay's stored events through the relay's
  own scan, which gives a second's events whole, so many events dated into one second can neither get a blob in use
  deleted nor hide a poster from the upload check; a relay with no scan is read over its socket only where the
  configuration says `socketOnly`. Takedowns and quarantines come over the control socket, each refusal carries
  `X-Reason` in fixed words, and the server logs counts alone. `templates/blob` has two profiles to start from:
  `public-images.json`, for photos anyone may see, open to reports, JPEG of up to 2 MiB, 4096 pixels a side and 4
  megapixels in all, with no metadata such as a location, from any key its relay accepted an event from, however long
  ago, each served once a classifier finds it clean and deleted when no event names it within two days of its upload, or
  none has for 30 days; and `sealed-transit.json`, for files sealed before they're sent, in chunks of up to 4 MiB, taken
  unread, served at once and deleted two days after their upload. No shared cache may stand in front of the server until
  a purger is configured. For the server, `blob` answers a declared size and type (`Rules.Preflight`), and a `Reason` of
  `blob` or `bloblife` is its id alone, the server giving its words (361019619, 42da37478, 34fa71f6a, bf247b18d,
  46e0555f5, bebae0454, b6efc6d68, c22b15e90, 4e42688b3, 57fe2c548, bd6ef3260, c3e9714a7, 9683a3274, e64d84b00,
  f3b485635, e79c5eac7, 655f5498a).
- **The relay module:** moderation for a relay's operator. Cases with ticket numbers and due dates (`cases`), in a
  journal that proves its own history (`casejournal`); intake of reports, sent privately as gift wraps to the report
  key, published as NIP-56 reports, or drafted by the relay's own services (`spool`), which opens one case for each,
  answers each report at once with its ticket number and when a decision is due, keeps no trace of who sent an anonymous
  one, and limits reports per key, device and network (`intake`); holds that hide reported content at once when enough
  long-standing reporters report it or its class is urgent, with a filing for cases the law requires reporting to an
  authority (`holds`); plans for each decision, carried out step by step on the relay's store, ban list, blob server,
  cache and search, resuming after a crash and recording when each step began and ended (`plans`, `executor`); an
  evidence store with retention dates and legal holds (`sealed`); and the ban list every part enforces (`bans`,
  `banfile`) (bf5d4fab9, 8edfb57ac, 2924d1ba7, 2d33ce12a, f1a1679d3, 07311074e, 452dcee47, 6ed38d9e1, cda867c31).
- **The relay module:** data-rights requests to a relay's operator (`rights`), each a case resolved within 30 days, the
  operator warned a week before and paged a day before, unless the operator publishes a period of its own, of 90 days at
  most. A request to vanish (NIP-62) keeps the key's registration record, sealed to the evidence key the operator keeps
  off the server; before anything is deleted, seals what each case it keeps holds, each open case about the key but a
  data-rights request and each order: what it's about; the key's events held for review for it and the photos traced to
  it; and, for a case about the key, the gift wraps to the key and every blob it owns, which the program's stores give
  through `Holdings`, a seam `rights.New` requires; then deletes the key's events, the gift wraps to it, its blobs and
  what the relay's modules keep of it, and refuses its events dated up to the request from then on. A request for an
  export, signed with the key (NIP-98), gets a link that works for 7 days to what the relay holds about the key, its
  cases with no reporter in them, its labels, bans and registration, sealed (NIP-44) to the key. Erasure orders from an
  outside rights system are taken only when its Ed25519 key signed them for this relay. The case IDs the relay's own
  modules open, under `draft:` and `rights/`, are reserved in `cases` (`IsReservedID`), and intake refuses a report
  under either as `ReservedID`, so no report takes a data-rights request's ticket number (1e526130f, 634913226,
  643ee4ad2, d66f55867, 734d03bac, 40b1e8335, 4a267c4a1, 7fedd360a, 51a3a54e8).
- **The relay module:** what an operator tells people of its moderators' decisions, always from its own key
  (`notices`). The author of what was decided on gets a notice that it was removed, held or approved, and a reporter an
  update that their report is acknowledged or what was done: private chat messages (NIP-17), gift-wrapped through the
  operator's mailbox, with the ticket number, the outcome, a removal's reason and the appeal a decision offers, written
  from the operator's own templates in the language of what the case is about, or else in its fallback languages. A
  decision's reason travels only there: a public label (NIP-32) says only removed, held or warning. The operator's
  reminders of its rules go out as long-form posts (NIP-23). When an author gave the operator a push pass as they
  posted, their device can be told that a notice waits, with nothing of the decision, one alert for each case, under a
  collapse ID no reporter can match with their report (084fcb262, f0222d357, 47e68bf4e, 715bf5186, b1dd5c2f9,
  3bce22120, 27075b64b, c03d7c15d, dffcbf124).
- **The relay module:** push. The profiles, templates and limits a push relay serves an app's pushes by (`push`), its
  request format from the side that sends (`pushenv`), a client for the services that send through it, such as a saved
  search's matcher (`pushclient`), and the check of the proof a push through a public pass carries (`pushproof`)
  (7e446b63a, 7f39816d7, f6c3b783b, f9979b24b).
- **The relay module:** a saved search's matcher beside a relay. A watch, the standing search a device leaves so it
  hears of new listings while its app is closed, holds only what a filter needs: the cells, topics, labels and kinds a
  listing must have one of, the least time between two alerts, the push pass sealed for the push relay, and its end; a
  search's words and prices stay on the device (`watch`). Its body is read strictly within the operator's limits, a
  listing is matched against it through `nip99`, and its alerts are paced, one at once, then at most one each quiet
  period, which the operator's limits make 15 minutes at least by default, with the count of the listings new to the
  watch meanwhile, so a listing that has alerted alerts no more when its seller bumps it or marks it sold. `watchstore`
  keeps each watch under the key that signs its requests, so another key can neither replace nor delete it, nor tell
  that it's there, in a journal that outlasts a restart and stays about as long as the watches kept: at most so many for
  one owner and in all, each gone at its end, found for a listing through an index by cell. A watch deleted or ended
  leaves the store's folder at the next `Expire`, which a matcher runs each minute or so, and a closed store holds none.
  It keeps nothing of the listings it matches, and logs counts alone (c928223cf, ee6f8e02f, ec3a88118, f4b1e8b93,
  62ba6c248, 30acbfea2, 14a4036d1, 0b1d0cdf4, 3596b8702, bddd6160d, d1ca526a4, 4b35baaff, f8eb0eaab).
- **The relay module:** running a relay. Instance files that describe one deployment, with names, folders and hostnames
  under one rule (`instance`, `config`), and a neutral sample instance and push templates for chats and listings to
  start from (`templates/`); the seams the services meet at (`contract`); and backups of a relay's lasting events and
  state files, sealed to a key kept offline, to a folder or S3-compatible storage, and restored without bringing back a
  listing that was removed, rejected or deleted (`backup`), through the `relay-backup` command, which restores only with
  `-approved` or as a `-dry-run`, never over a newer state file, and never backs up gift wraps (c650ade8a, c5a285d45,
  0cfb34cd8, b47ccec15, ed755f5cb, 753d82d3f, 0340762ef, 32f242cf5, ee3588e4a, b39a9f861, d429488ae, 0facf5e50).
- **The relay module:** outside checks of an instance, made as the people who use its modules reach them, which tell its
  operator when one stops doing what it should, and again when it's back (`monitor`). Each round runs the instance's
  canaries on the monitor's clock, each within a time limit: a relay's information document (NIP-11), a kind it accepts
  written with a short expiry and read back, and a kind its policy refuses; a gate's login (NIP-42); a listing of the
  monitor's own found by the search relay; a blob server's HEAD of a blob; and a push relay's sealed hello. The operator
  hears once of each change of state, a round's changes in one message, by a webhook, whose URL and credential the
  instance's secrets hold, or as private messages gift-wrapped to their npub and published on a relay the instance names
  (`canaries.alerts.giftWrap.relay`), which can be one the instance doesn't run, so an alert still goes out while its
  own relay is down; and what it last told outlasts a restart (`ToldJournal`, the command's `-state` file), so a monitor
  that starts again tells what changed while none ran, a canary that recovered meanwhile as passing; alerts and logs
  carry fixed words, never a module's own text, a URL, a key or what an event holds. The instance file's `canaries` give
  how often to check, the kinds and the listing to check with, the secret holding the monitor's key and where its alerts
  go, and the `relay-monitor` command runs the checks from that file. An accepted canary kind that relays never store
  (20000 to 29999) is refused, and so is a canary listing that names a tag the canary sets itself (d, t, title or
  expiration), and the neutral sample instance has canaries to start from. For the monitor, `nostr` reads a relay's OK
  and AUTH messages and writes a client's EVENT and AUTH, with NIP-42's login event (70cd11fd1, def2fabb2, 01c142281,
  80b65ffb3, 0cccc9675, d53f7b422, 5e00efcb9, 373a7ac0f, 676104b00, 9a31750fd, dde16e439).
- **The relay module:** test support for code built on it, which only tests import: the relay vectors, read strictly
  against their manifest (`vectors`); a clock a test moves by hand, random bytes that are the same on every run and
  folders that go when the test ends (`testkit`); and test doubles beside the packages they stand in for: a signer and a
  key holder worked out from short seeds, the same people as in the kits' test support (`nostrtest`, `sealtest`), a
  relay to follow (`followtest`), a blob store in memory with the rules every store keeps (`blobstoretest`), a fake of
  each service seam (`contracttest`), a write rule's inputs and the facts a relay keeps (`policytest`), the modules a
  monitor's canaries reach, a relay and a push relay served in the test's process (`monitortest`), and a push relay's
  side of its format (`pushenvtest`) (c7248f27f, d78aefdac, 1f30b021a, a1954ec6e, 056b81c23, e55c04c7f, 753d82d3f,
  063088d5f, 7f39816d7, 612118c5b).
- **Relay vectors:** `relay-vectors/`, what the kits make for the inputs a relay also handles, so a relay's own tests
  check that it does the same: 26 areas and 728 cases, among them geohash cells, folded text and search tokens,
  deletions and requests to vanish, labels, reports and lists, proof of work, NIP-98 and Blossom authorizations, relays'
  answers and information documents, area posts and watches, listing events, push requests and passes, report
  catalogues, tickets and text screens. The kits' tests make and check them on every run, `MANIFEST.json` gives each
  file's SHA-256 and count of cases, and `Tools/relay-vectors/run.sh` writes them again (d18b22348, 47e1ea0bf,
  acd872075).
- **The repository:** CI on GitHub's free runners for every pull request and push to `main`, weekly and on demand: the
  tools' tests, the publish guard over every tracked file and the String Catalog check on Linux; the whole suite on
  macOS, at most eight test cases at a time, and, once the macOS job has ended, on an iPhone simulator, which a pull
  request only builds for; and the relay module in `relay/`, with the Go its `go.mod` names: a gofmt check, its
  dependencies checked against `go.sum`, with and without the workspace, `go vet`, and `go test` with the race detector.
  The release gate runs the Mac suite eight test cases at a time too. CONTRIBUTING.md says what each job runs and how to
  run the same checks before you push (9e16a35be, fb5cc90ed, a69a47af2, 33a879112, 838107d17, 8086b13af, 49b020828,
  2c5a1a46c, fa4b11700, 62f8aae88).

### Changed

- **NamusKitCore:** `DataWipe.Phase` has a new case, `.withdraw`, and `KeychainSecretStore.Protection` two,
  `.whenUnlockedSynced` and `.afterFirstUnlockSynced`, so a `switch` over them that lists every case needs them too
  (02a59e71b, d6adde2fa).
- **NamusKitIdentity:** `IdentityError` has new cases, `notSaved`, `cancelled` and `strengthAboveLimit`, so a `switch`
  that lists every case needs them too (b12728467, dbd332719).
- **NamusKitAPI:** `WriteBudget`'s `burst` and `refillPerSecond` are read on the budget, with `await`, as a relay now
  changes its budget's pace to the write buckets the relay publishes (4e86be1a2).
- **NamusKitNostr:** it depends on NamusKitAPI now, for `BlossomClient`, and on NamusKitIdentity and NamusKitSync, for
  keys kept in a `KeyRing`, attested logins and the outbox transport (716258286, fd1429a97, ee8aa5798).
- **NamusKitNostr:** a pool keeps each relay's health, on by default. A relay that fails 3 times in a row rests for a
  minute, twice as long after each later failure up to an hour, and 6 hours after an answer no relay would give; one
  that refuses writes has them paused, for a minute after `rate-limited:` and 15 minutes after `blocked:`, `restricted:`
  or a final `pow:`, each pause twice the last up to 6 hours, while reading from it goes on. Set it with
  `RelayPool(health:)`, a `RelayHealthPolicy` whose `exempt` relays, such as the app's own, never rest or pause (none is
  exempt by default), or pass `nil` for none; `RelayPool.health`, a `RelayHealth`, ranks the relays and changes the
  exempt ones (96b010fe6, 651e41b2b, 6587d7c60, 15a2784be).
- **NamusKitNostr:** what a relay's health changes. A publish skips a relay that has its writes paused, and one that
  rests when the write doesn't need it and another relay can take it, and lists each in `PublishResult.deferred` with
  why and its wait (`PublishResult.Deferral`); `relaysTakingEvents()` leaves both out. A subscription asks a resting
  relay too, but its end of stored events doesn't wait for it unless every relay rests, while one with no time limit,
  `subscribe(to:on:id:storedEventsTimeout: nil)`, waits for every relay, a resting one too. So a report, an area post or
  its withdrawal, a listing change and a saved listing that the pool holds back during a write pause are rate limited
  for the time left on the pause, and in NamusKitModerationNostr a block list saved during one goes with the first save
  after it (bebfbb975, 5103f6658, 8fe7d5f68, dbedd9e09, 81e545d52, 86066b0df).
- **NamusKitNostr:** a relay paces the events it sends with a write budget, on by default (`Relay(pacing:)`, a
  `Relay.Pacing`; `nil` sends each at once): 30 at once, then 1.5 a second, with `.normal` writes leaving the last 3 for
  `.high` ones and `.low` ones the last 10, so background work never holds up what a person just typed. A pool paces
  each relay no faster than the write buckets it publishes (`RelayLimits.writesPerNetwork`, `writesPerKey`), and a
  plan's priority reaches each relay's write (`Relay.publish(_:priority:)`, `.normal` by default). A `rate-limited:`
  answer holds every write for the wait the relay asks, a minute at most, and a publish waits at most 2 minutes for its
  write, or ends timed out, unsent (3bb42ec1d, e9a653951, d0eda01ad, 2de1b4cae, d77d1c9e0, 7c3186ff9, 4e86be1a2).
- **NamusKitNostr:** a pool no longer sends a relay an event it would refuse: one that has expired (NIP-40), or one
  larger than the relay's published message length, 69,632 bytes when it publishes none; under a plan, one about to be
  older than the window the relay publishes is made again instead. A relay's `replaced:` and `deleted:` answers, new
  codes in `RelayReason.Code`, are refusals, never a retry (f45020b67, aa9b44e9e, d07ba0fd4).
- **NamusKitNostr:** a relay no longer delivers an event that has already expired (NIP-40) as it arrives: set
  `Relay.Configuration.dropsExpiredEvents` to false to keep them, as an archive does (e5ec84eba).
- **NamusKitNostr:** a relay login belongs to its connection: when the relay moves to a new one, the old connection's
  unfinished login is cancelled and never sent. A signer or proof that fails, or doesn't finish within the credential
  timeout, counts as a refused key, so what the relay held for the login goes on as refused instead of waiting; and at
  most 16 keys log in on one connection (`Relay.Configuration.maxCredentialsPerSocket`), the others left out and counted
  in the log (14b3daea6, 8f69e57f6, e03ad6a17, fe56731ba).
- **NamusKitNostr:** a relay that leaves a pool, removed or replaced by `add(_:)`, has the pool's subscriptions on it
  closed before it stops: each subscription's reader gets `.closed` for it, with a reason that has no code, and the end
  of stored events no longer waits for it (4832eb938).
- **NamusKitNostr:** `EventAddress` is now `Event.Address`, nested as `Event.ID` is, and an event gives its
  `identifier`, the value of its `d` tag, and its `address` (d2baa5c3f).
- **NamusKitNostr:** `ListEvent`'s items are `ListEvent.Item`s (a person, an event, an address, a topic, a word, or any
  other tag as it is), a set has its `identifier`, and a `p` or `e` tag with more after its key or ID still names that
  person or event. It writes with `unsigned(sealedBy:createdAt:discardingUnreadable:)`, named as the other codecs'
  writers are, in place of `event(sealedBy:createdAt:)`, and opening it throws a `SignerError`. Private items another
  app sealed in the older NIP-04 form, or that don't open, are kept as `unreadablePrivateContent` and never written over
  unless the writer is told to discard them (`NostrError.unreadableListContent`), and `init(unopened:)` reads a list's
  public items while the signer can't open the private ones (30cbaa342, e15892d6b, 1278a2ab2).
- **NamusKitNostr:** the NIP-09 deletion builder also refuses a request that names no kind
  (`NostrError.invalidDeletion`), as relays that check deletions by kind ask: give the kind of each event `ids` name
  (e3a1a6258).
- **NamusKitNostr:** `NostrError` has new cases, `unsupportedEntity(prefix:)`, `identifierTooLong`,
  `invalidRequestToVanish`, `invalidCursor`, `noRelayAnswered`, `cancelled`, `unsupportedByRelay(nip:)`,
  `strengthAboveLimit`, `requestNotTaken(refusals:retries:)` and `unreadableListContent`; `RelayReason.Code` has
  `replaced` and `deleted`; and `ClientMessage` and `RelayMessage` have `count` (NIP-45). A `switch` over them that
  lists every case needs them too (4047f1af3, d07ba0fd4, 77aa711c2, fd7d75f8e, 01518b5a4, e15892d6b).
- **NamusKitSync:** the outbox saves its entries in format 2, which holds an item's replacement key. This version still
  reads format 1, and an earlier one keeps a format-2 entry for a newer version instead of sending it (f7fe8460b).
- **NamusKitMessaging:** a group's members come from the group itself, NamusKitGroups' store or the app's own
  `GroupMembership`. A member who joins or leaves is messaged, or not, at once, a member who was removed is still taken
  in only during the group's grace period, and sending in a group you're not in throws `MessagingError.notAMember`
  (c354a0d80, cf54ed19b).
- **NamusKitMessaging:** a message is named by its `Message.Key` (its conversation, author and ID) to react, edit,
  delete, resend, remove, load, page and mark read, so two people who happen to use the same ID never act on each
  other's messages (4bd60a81a).
- **NamusKitMessaging:** a message has a history date, which places it, beside the sender's date, which it shows: a
  reply from a phone whose clock is behind is listed after the message it answers. Messages are kept for as long as the
  app's retention counts from their arrival (`receivedDate`), not from the sender's clock, and one that arrives before a
  cutoff the app set in the future isn't acknowledged. Message stores move to schema v2 on first open, and to v3, for
  parts (605c97090, 37037cadf).
- **NamusKitMessaging:** `Message.ID` and `Conversation.Subject` take the kits' one identifier shape: `Codable` as their
  bare text, through the same check as their initialisers (an ID is 1 to 128 bytes), and a dictionary keyed by them is
  coded as an object. Text they refuse doesn't decode (7cb311454, b1f302ca7, 72362e856).
- **NamusKitMessaging:** `Conversation.ID` has a new case, `.about`, so a `switch` over it that lists every case needs
  it too (b1f302ca7).
- **NamusKitCallsRTC:** `PeerCallMedia.signals()` documents that a loop waiting for signals keeps the media in memory,
  so cancel the loop's task to release it (c57143364).
- **NamusKitMedia:** `MediaError` has new cases for photo hosts, `hostUnavailable`, `hostRefused`,
  `rateLimited(retryAfter:)`, `unauthorized` and `tooLarge`, and `metadataNotRemoved`, for a photo that keeps metadata a
  host won't publish, so a `switch` that lists every case needs them too (0ceb39f0c).
- **NamusKitNotifications:** a muted person's notifications and pushes are held back or arrive quietly in every thread,
  as a muted conversation's are (`Notifier`, `PushContentRewriter`; 4c520f77b).
- **NamusKitNotifications:** it depends on NamusKitAPI and NamusKitIdentity now, for the push relay client and its
  install key; and `NotificationError` has new cases, `noPushToken`, `installKeyUnavailable`, `audienceRevoked`,
  `sealingFailed`, `withdrawalUnfinished` and `withdrawn`, which a `switch` that lists every case needs too (2018c5bf6,
  fdc9ca643, 1914cb116, c5bdddca6).
- **NamusKitPlaces:** `LocationShare.stop()` on a share that has already ended now returns once its end, if still on its
  way, has been handed to the sender, as it does for a share it ends itself (55daa93bb).
- **NamusKitListings:** it depends on NamusKitMedia now, for the photos `AreaListingService` prepares and hosts
  (0553d9850).
- **NamusKitListings:** `InMemoryListingService` searches through `ListingQuery.matches`, so each word typed matches at
  the start of a word in a listing's title or details: "bike" finds "e-bike", but "cycle" no longer finds "bicycle"; a
  Hindi word matches however its nasal is written, even while it's still being typed, and a Chinese, Japanese or Thai
  word inside a title is found, as the on-device search index finds it. A search by price finds only listings priced in
  the marketplace's currency, which the service takes as `currencyCode:`, "XXX" for none by default, so until it's given
  one a search by price finds nothing; and it finds a listing priced as a range when any part of the range is within the
  prices searched (2f1807dfb, 89506d482, 560ee0d15, 721e3cdbe).
- **NamusKitListings:** `ListingsSnapshot.nextChange(after:lifecycle:negotiation:)` takes the marketplace's offer rules
  (`negotiation:`), so the first moment an offer may be answered counts as a change: pass the rules the app's
  `ListingCenter` applies, its policy's `negotiation` (77c5f0d41).
- **NamusKitListingsNostr:** it depends on NamusKitPlacesNostr and NamusKitMediaNostr now, for the area posts and the
  photo host, and no longer on NamusKitAPI (e04969d8d).
- **NamusKitListingsNostr:** `NostrListingService` is a struct composed from the generic parts, and its initialiser
  takes a `NostrSigner` and the app's `PersonKeys` (`people:`), with no `makeRelay:`. By default it names people by
  their key's npub (`PersonKeys.npub`), no longer by the key in hex: make the app's `ListingCenter` with the service's
  `owner` as its account, so the person's own listings stay theirs to change. Its `Configuration` needs the
  marketplace's `indexing:` (a `ListingIndexing`, with its currency), reads a held listing by `heldAnswer:`, a
  `RelayReason.Pattern`, and takes the marketplace's `policy:`. `ListingEventFormat` takes the relay's published limits
  (`relayLimits:`) in place of `maximumEventBytes:`, and files labels under "ugc" by default, no longer "listing";
  `ListingEventCodec` is an `AreaEventCodec`, which writes a listing's own content and tags with `encode(_:)`. The
  service keeps its records in the folders "area-listings" and "listing-posts", which a data wipe erases once the app
  adds the service's steps with `register(into:)`. It no longer reads "listing-relays", where it kept the relays each
  listing went to: a listing posted with an earlier version is deleted from the app's relay and the mirrors configured
  now, and nothing removes that folder, so the app can delete it. A deletion still under way when the app upgrades isn't
  finished, nor are the photos it had still to delete from the photo host: an app that wants it finished deletes the
  listing again before it removes the folder, or accepts that those copies stay (ba5be16ef, e04969d8d, 4771e6745,
  ae20f17ff).
- **NamusKitListingsNostr:** a listing is filed in its place's cells from length 3 to 6 and placed at the centre of the
  finest, about 1.2 by 0.6 km, where `ListingEventFormat` tagged lengths 3 to 5 by default, the finest about 5 km
  across: a listing tells a finer place than before, and the lengths are no longer the app's to set (e04969d8d,
  ba5be16ef).
- **NamusKitListingsNostr:** a search by a region whose code is a geohash cell listings are filed in, of length 3 to 6,
  finds the listings filed in it, where `NostrListingService` answered every search by region with
  `ListingsError.unsupported`; a search by any other region still throws it (af0b3502f).
- **NamusKitListingsNostr:** pausing a listing, or closing it without a sale, withdraws it from the relays with a
  deletion (NIP-09), which waits for the mirrors as a listing's deletion does, and resuming publishes it again, where
  the service published it as paused or closed; a listing resumed before the mirrors have the deletion stays live. A
  sold listing stays on the relays, marked sold, until its sold lifetime ends, with no deletion after it (ba5be16ef,
  88cfdc364).
- **NamusKitContacts:** `ContactStore` keeps no blocks: it asks the app's one block list through its new `isBlocked:`
  parameter, such as NamusKitModeration's `BlockList` reader, and a request waiting with someone blocked ends wherever
  they were blocked, and stays ended once they're unblocked. Its file moves to format 2, without blocks: a format-1 file
  still opens, but the blocks it held aren't carried over, and an earlier version refuses a format-2 file as newer
  (f7721291b, b41370332).
- **NamusKitUI:** clear glass over photos and video dims the picture under it to 54%, so white words on it read at 4.5:1
  even on the brightest picture (30de38cd2).
- **NamusKitUI:** with Button Shapes on, everything a person acts on has at least a thin edge: text buttons are
  underlined, and borderless icon buttons get an edge (3c9708a9f).
- **NamusKitUI:** haptics play only on the person's own tap or activation, never on a change the app makes:
  `QuantityStepper`, a chip toggle such as a filter, `ActionTile`, `VoiceClipPlayer` and `ReactionPicker` (8d5a64025,
  ba2d8e465, 2df46334b).
- **NamusKitUI:** a price, and an auction's highest bid, roll to a new amount; with Reduce Motion on, the number changes
  in place (bad529f69).
- **NamusKitUI:** `ProductSummary.price` is a `Pricing`, so product and deal cards show a range, such as from ₹899 to
  ₹1,299, and a price per period, such as ₹15,000 a month; a discount shows only on a single price paid once (6a901febc,
  581f31580).
- **NamusKitUI:** a price range on a filter's quick chip or token shows in short form, with the currency symbol once,
  such as "₹1L – 3L"; VoiceOver still reads both amounts in full (afaed326f).
- **NamusKitUI:** `FormField`'s menu takes `FilterFacet.Option`, the kit's one option type; an option that isn't
  available shows disabled and can't be chosen (823535797).
- **NamusKitUI:** `CheckedField` shows its label above the field, as `FormField` does, with a separate optional prompt,
  and so do `DeliveryCheck`, `LocationPicker`'s postal code and `CouponField`. Its check, and so theirs, runs to its end
  even if the field goes, the answer shows only while the field does, and a check the app cancels ends quietly instead
  of leaving the spinner (3d0e61260, 4a52a3e80).
- **NamusKitUI:** `CouponField` is drawn by `CheckedField`: a refused code plays the warning haptic, the line under the
  field uses `CheckedField`'s symbols, the buttons are the regular size, and VoiceOver reads the app's message by
  itself. Apply, a refused code and a failed apply are logged under `ui.checked-field`; `ui.coupon-field` keeps Remove,
  "applied" and the coupon's reason (4a52a3e80).
- **NamusKitUI:** `BidPanel`'s amount field is a `FormField` value field, with the currency symbol beside the digits;
  its log moves from `ui.field` to `ui.form-field` (39915b4be).
- **NamusKitUI:** `AddressForm`'s phone number and `ReviewComposer`'s rating and photos log their validity under
  `ui.form-field` (a3a222f64).
- **NamusKitUI:** `ProviderCard` shows several checks, each with its words, and can explain each one from its badge or a
  VoiceOver action: it takes `verifications:` (f7c0f3040).
- **NamusKitUI:** a report form's send runs to its end even if the form goes, and a send the app cancels is no longer
  shown or logged as a failure (0751b4638).
- **NamusKitUI:** `SafetyMenu`'s button is called "More Actions" by VoiceOver and Voice Control, like every menu of more
  actions in the kit (8a92dac47).
- **NamusKitUI:** `StepFlowTemplate` has a new first generic parameter, `Field`, which is `Never` for a flow with no
  fields (c4e862f29).
- **NamusKitUI:** an action bar's busy button keeps its title beside a spinner, like every busy button in the kit
  (781bc0370).
- **NamusKitUI:** when a person chooses a page's action through VoiceOver, `PagedFeedTemplate` logs `menuItemChosen`
  with the action's place, as every kit menu does (c97022045).
- **NamusKitUI:** `Carousel` stops its own paging while its page in view holds a zoomed `ZoomableImage`, and only then;
  a zoomed photo comes back whole when it's swiped away and back to (c332ace76, 847b69077, 73298fdc2, 1cb1df120).
- **NamusKitUI:** the samples, pages and their sample data left NamusKitUI for NamusKitUIGallery, a target with no
  product, so an app that links NamusKitUI builds none of them and reaches only the kit's public API (1eb39cd96).
- **NamusKitUI:** buttons, menu items and actions have English names in title style, such as "Add to Cart",
  "Mark as Verified", "See All 4 Answers" and "Return to Call". VoiceOver and Voice Control use the same names, so a UI
  test that finds one by its English name needs the new one. Hints, states and questions keep sentence style
  (0750d508c, b9ddec6f1).
- **NamusKitChatUI:** the conversation model works in the app's own identifiers: the app's `ConversationService` hands
  over `ConversationRecord` and `MessageRecord` values, people are NamusKitCore's `PersonID`s, every message action
  takes a `MessageRecord.Key`, and `MessageItem.inReplyTo` is a `MessageRecord.Key?` (29e77f578, 850161c4d).
- **NamusKitChatUI:** it no longer depends on NamusKitMessaging, NamusKitIdentity or NamusKitSync. It builds with
  NamusKitCore, NamusKitUI and NamusKitMedia alone, and an app puts any backend behind `ConversationService`;
  NamusKitChatMessaging puts NamusKitMessaging there (850161c4d, 6820c76b1).
- **NamusKitChatUI:** messages are placed, days started and runs grouped by each message's place in history, so a sender
  whose clock runs behind no longer jumps above earlier messages; each bubble still shows the sender's time (b013281fd).
- **NamusKitChatsUI:** the inbox runs on an app's own backend. It reads conversations and messages by the app's own
  identifiers through an inbox service, a directory of people, groups and subjects, and a message search, and no longer
  builds in NamusKitMessaging, NamusKitContacts or NamusKitGroups; NamusKitChatMessaging puts them there (8454cde29).
- **NamusKitChatsUI:** a row is titled only by the name the app vouches for; a name a stranger gave themselves shows
  apart, and a person's checks and highlight come from the app (8454cde29).
- **NamusKitChatMessaging:** message search rebuilds its index once after the update, so it finds messages again, and
  two people who used the same message ID both show in results (ddaf5199e, fbef051de).
- **NamusKitChatMessaging:** `MessengerInbox` takes the app's `BlockList` (`blocks:`): someone blocked anywhere in the
  app leaves the inbox at once, and comes back when unblocked. The kit depends on NamusKitModeration now (f7721291b).
- **NamusKitContactsUI:** muting someone from their profile mutes their notifications too: `ContactProfileModel` takes
  the app's `MuteList` (0e3159a50).
- **NamusKitContactsUI:** someone who isn't a contact shows by the start of their fingerprint in contact requests,
  received invites and cards, with the name they gave kept apart: the inbox's rule, which a calls directory can now
  follow too (`PersonName`; d05833b23).
- **NamusKitContactsUI:** `ContactListModel` and `ContactProfileModel` take the app's `BlockList` (`blocks:`), and
  `InviteModel` its reader, so a block made on any screen shows on every other at once and ends a request waiting with
  that person; `unblock` no longer throws, and a full block list still throws `ContactsUIError.blockListFull`. The kit
  depends on NamusKitModeration now (f7721291b).
- **NamusKitListingsUI:** a listing card's cover loads the photo's smaller copy, `Listing.Photo.thumbnailURL`, where the
  backend keeps one (4823a0706).
- **NamusKitPlacesUI:** `LiveLocationModel.extendSharing(_:by:)`, asked for just as the share expires while its end is
  still on its way, now always holds that end back and extends the share. Before, timing decided between that and
  `PlacesUIError.notSharing` (55daa93bb).
- **NamusKitApp:** when the app gives its mark, the start-up screen is the brand's colour edge to edge, with the mark or
  event art drawn large above an on-colour progress ring; VoiceOver still skips the mark (98ac14180).
- **NamusKitUIGallery:** sample phone numbers come from the fictional +44 7700 900xxx range, and the calling-code list
  starts with the UK; the samples, previews and examples in the documentation name invented people; and the sample data
  names no real scheme: the payment system is a neutral bank app with a payment ID, a profile's compatibility table uses
  made-up areas, and the read-receipts setting is found by "ticks". `SampleChatSubject` is now `SampleChatParty`, so
  "subject" means only what a conversation is about (bddce2e7c).
- **Hindi, Tamil and Telugu:** the kits' words in these languages are marked reviewed ("translated") in their String
  Catalogs, so the release gate's word check passes them. Each language was reviewed by an AI reviewer for meaning,
  naturalness, register, consistency and plural forms, and a second AI reviewer checked each change the first proposed
  before it was applied; no native speaker has reviewed them yet (d6851d376, fa17fcc58).
- **The repository:** the kits have versions from 0.1.0: install with `from: "0.1.0"`, or
  `.upToNextMinor(from: "0.1.0")` while the version is 0.x, instead of the `main` branch. From 0.1.0, public API is
  deprecated before it's removed, except in the three kits still marked as a draft (NamusKitLanguage,
  NamusKitRenderer and NamusKitRendererTesting), and the latest minor version gets security fixes (0395a11bb, e3077a05a,
  010047576).
- **The repository:** the Nostr conformance check, `Tools/nostr-conformance/run.sh`, also runs both ways against the
  relay module's Go packages: they open NamusKitNostr's NIP-44 payloads and gift wraps, and write their own events,
  payloads and gift wraps, which NamusKitNostr verifies, opens and unwraps. It needs Go 1.26 or later, fails when any
  check is skipped, and runs the publish guard over every fixture it writes (aa2b8d051, e264a5f59, c352c39a2,
  74db9176c).

### Removed

- **NamusKitIdentity:** `IdentityStore`: use `KeyRing<Identity>` with the namespace the store used, "identities" by
  default. It takes the store's calls, logs under "identity.key-ring" in place of "identity.store", and reads the
  identities where the store kept them, in the same bytes: the list of names under `<namespace>` and each identity under
  `<namespace>/<name>`. Add its `wipeStep()` in place of `register(into:)`: the step is `keys:<namespace>`, where the
  store's was `identities:<namespace>`. A resumed wipe runs only the steps its journal lists, so while a device may
  still hold a wipe left pending by a version that used the store, also add
  `DataWipe.Step("identities:<namespace>", phase: .finish) { try await identities.removeAll() }`, or that wipe finishes
  with the identities still stored (7860453ec).
- **NamusKitNostr:** `EventSigner`, and `PrivateKey` as a signer: use `NostrSigner`, with `LocalSigner(key)` for a key
  in memory, wherever an `EventSigner` went, such as `BlossomClient`'s `upload` and `delete`. A Blossom upload or
  deletion cancelled while its signer works ends as `APIError.cancelled`, and a signer's failure comes as
  `APIError.signingFailed` with its `SignerError` (61152f98e).
- **NamusKitNostr:** the forms that took a `PrivateKey` where a signer goes. In place of `GiftWrapping`'s
  `wrap(_:for:sealedBy:tags:at:)` and `unwrap(_:with:)` with a key, pass a `NostrSigner`, such as `LocalSigner(key)`,
  and `await` them: they throw a `SignerError`, with what the wrap itself refuses, such as `NostrError.authorMismatch`,
  as `.malformed`. An app that gave the wrapping larger `limits` gives its `LocalSigner` the same, as in
  `LocalSigner(key, limits: wrapping.limits)`, since the signer seals and opens. In place of `Relay`'s `credentials:`
  and `setCredentials(_:)` with keys, give a `RelayCredential(signer: LocalSigner(key))` for each key (85f397954,
  f92c617b9, f683a6c82).
- **NamusKitNostr:** `RelayPool.publish(_:to:)`: use `publish(_:plan:)` with `PublishPlan(relays:)` given the same URLs,
  or `PublishPlan()` for every relay. The result's `outcomes` is what the old call returned, each relay's answer by its
  URL; a relay the event isn't sent to, because it would refuse it or the pool's health defers it there, has no answer,
  and the result's `verdict` says what to do next (98d50973d).
- **NamusKitMessaging:** `Conversation.isMuted`, its initialiser parameters, and `unreadCount(in:includingMuted:)`'s
  `includingMuted`: mute conversations and people with NamusKitNotifications' `MuteList`, which also decides what a
  badge leaves out. A store moving to version 2 drops the column (4a4ee3503).
- **NamusKitMessaging:** the methods that took a message's ID alone, and `markRead(in:through:)`: use the forms that
  take a `Message.Key` (4bd60a81a).
- **NamusKitMessaging:** `Conversation`'s participant list: a group's members come from its `GroupMembership`
  (c354a0d80).
- **NamusKitMessaging:** `removeMessages(sentBefore:in:)` and `loadMessages(in:sentSince:limit:)`: use
  `removeMessages(before:in:)` and `loadMessages(in:since:limit:)`, which go by the history date (605c97090).
- **NamusKitNotifications:** `MuteList.mute(_:until:)`: use `mute(_:for:)` with a `MuteLength` (717879fdf).
- **NamusKitMedia:** `PreparedPhoto`'s initialiser, and setting its image, thumbnail and placeholder: get a prepared
  photo from `PhotoProcessor.prepare(_:settings:)`, so a photo host can trust the metadata it says it kept (191711b13).
- **NamusKitPlaces:** `Geohash.cells(containing:lengths:)`: use `chain(lengths:)` on the cell at the longest length, as
  `Geohash(coordinate, length: 5).chain(lengths: 3...5)` (ee44d114f).
- **NamusKitListingsNostr:** `NostrListingService`'s `makeRelay:`: give it to the pool, `RelayPool(makeRelay:)`, which
  reaches a relay a publish names that it has none for, such as a mirror the app has since dropped. `Configuration`'s
  `heldReasonPrefix`, now `heldAnswer`, and its `pageSize` and `lifecycle`: the page size is in `policy`, an
  `AreaListingService.Policy`, and the standard lifecycle applies. `ListingEventFormat`'s `lifetime` and `soldLifetime`,
  now the policy's too, and its `geohashLengths`: a listing is filed at fixed lengths, 3 to 6. `ListingEventCodec`'s
  `event(for:)` and `listingID(for:by:)`, now the area post service's, and `listing(from:)`: use `decode(_:)`, which
  names the listing by its key, the event's `d` tag, where `listing(from:)` named it by its address (ca1f31539,
  73adb53c3, ba5be16ef, e04969d8d).
- **NamusKitContacts:** `ContactStore`'s `block(_:)`, `unblock(_:)` and `isBlocked(_:)`, `Limits.maximumBlockedIDs`,
  `Snapshot.blockedIDs` and `ContactsError.blockListFull`: block in NamusKitModeration's `BlockList`, and give the store
  its reader through `isBlocked:` (f7721291b).
- **NamusKitUI:** `FilterFacet.RangeFormat`: a range facet takes a `NumberFormat`, with the same case names (`.number`,
  `.currency(code:)`, `.percent`, `.length`), so most code builds unchanged, and code that names the type writes
  `NumberFormat` (1b441ae5b).
- **NamusKitUI:** `FormField.Option`: use `FilterFacet.Option` (823535797).
- **NamusKitUI:** `PriceLabel(from:to:)`: use `PriceLabel(_:caption:emphasis:isAvailable:)` with a `Pricing`, which
  keeps its rules (ends in order, equal ends shown as one price, mixed currencies never drawn as a range) and adds
  periods (6a901febc).
- **NamusKitUI:** `ProviderCard`'s initialiser for a single verification: use `verifications:` (f7c0f3040).
- **NamusKitUI:** `ReportForm`'s and `SafetyMenu`'s `detailsRequired:`: mark the reasons that ask for details with
  `ReportForm.Reason(id:title:requiresDetails:)` (666159673).
- **NamusKitUI:** `CouponFieldTokens`' `buttonControlSize`, `appliedSymbol` and `rejectedSymbol`: a coupon field takes
  `CheckedField`'s size and symbols (4a52a3e80).
- **NamusKitUI:** `StoryViewer`'s `progress:`, now that the viewer keeps the time, and `onZoomChange(_:)`, now that
  `Carousel` follows its page's zoom itself (c332ace76).
- **NamusKitChatUI:** `MessengerConversationService`, now NamusKitChatMessaging's; `ComposerMode.messageID`, whose cases
  now carry a `MessageRecord.Key`; and `ContentKind(_:media:)` and `DeliveryStatus(_:)` for a NamusKitMessaging
  `Message`: use `ContentKind(_:media:)` with a `MessageRecord`, and the record's status (29e77f578, 850161c4d).
- **NamusKitChatsUI:** `InboxModel`'s initialiser over a NamusKitMessaging store: use NamusKitChatMessaging's
  `MessengerInbox`, whose `model` is an inbox over the messenger and its store; `MessageIndexer`, now
  NamusKitChatMessaging's; `MessagePreview(_:)` for a NamusKitMessaging `Message`: use it with a `MessageRecord`; and
  `MessageMatch.ID`: a match's `id` is its message's `MessageRecord.Key` (8454cde29).
- **NamusKitContactsUI:** `MuteStore`, `InMemoryMuteStore`, and `ContactProfileModel`'s `mute(for:)` with a `Duration`
  and `mute(until:)`: give the model NamusKitNotifications' `MuteList`, and use `mute(for:)` with a `MuteLength`
  (0e3159a50).
- **NamusKitContactsUI:** `ContactProfileModel`'s `ownIdentity:`: the safety number uses the store's own,
  `ContactStore.ownIdentity` (7b9b9d0d4).

### Fixed

- **NamusKitCore:** a duration longer than an `Int64` of whole seconds, such as one a crafted media file's header can
  give, no longer stops the app when a kit converts it to milliseconds or seconds; it counts as the longest time instead
  (527d78ebf).
- **NamusKitCore:** a kit's service and a screen reading its state no longer freeze when the screen stops reading just
  as the state changes, for example when a listing's chat closes while its listings update (abc083e0f).
- **NamusKitAPI:** `SwitchableRoute` passes on the changes its direct and private routes signal, as
  `NetworkRoute.changes()` promises: each change while a session it handed out took that route since the last change, so
  a custom route's change is no longer lost inside a `SwitchableRoute` or `PrivateNetwork`'s `direct:` route
  (673431949).
- **NamusKitAPI:** a `SwitchableRoute` no longer freezes when a connection using it closes just as its switch, or one of
  its two routes, changes. Before, every later request on it waited for good, sockets could stay open on the route they
  were to leave, and `PrivateNetwork` neither started nor stopped Tor (17c3f5a42).
- **NamusKitRealtime:** when the network route changes while a connection waits to retry or waits for a network, a
  socket still draining after a handover closes at once, instead of staying open on the old route for up to the drain
  time (501c6d3fa).
- **NamusKitRealtime:** the test sample in Getting Started waits for the connection before each step and hands over to
  the new network, instead of waiting forever (fd41ad714).
- **NamusKitRealtime:** a connection says it's connecting before its socket opens, and that it waits to retry as soon as
  the retry is set. Its retry, its retry after a handover and the old socket's drain wait from when they're set, however
  late their task starts. When the network changes while a connection waits out a server's `Retry-After`, its next
  attempt no longer comes later than the server asked (01118b970, 89d32bfa1, 247e711e7, b9cd965dd).
- **NamusKitRealtime:** `ScriptedNetworkMonitor` and `ScriptedServer`, used in tests, let a reader stop watching while a
  path or a route change is on its way to it, instead of hanging the test (00b5b5b0f).
- **NamusKitNostr:** a subscription made, or an event sent, while a relay moves to a new connection on another network
  is no longer lost: the new connection takes over once its setup ends, with what was made meanwhile, and the old
  connection's challenges and refusals no longer undo its login, so what the old one refused goes again on the new one.
  A setup given up on while it waits for the relay's challenge no longer logs that no challenge came (83cbd3e69,
  d33c50231).
- **NamusKitMesh:** a `Mesh` no longer gets stuck when a reader stops reading its messages, or its state, just as one
  reaches it (0c55d37aa).
- **NamusKitMessaging:** an event of a kind this version doesn't know, naming a group, is answered only when the group
  admits its sender, so a stranger can't use it to learn that the identity is in use (4ac98eaf4).
- **NamusKitMessaging:** messages sent in a chat cleared up to a future date are kept and shown (4eb43399f).
- **NamusKitGroups:** `GroupStore.admitsMessage` admits a current member without reading the group's keys, so a member's
  messages still come in while the device's keys are locked (875d6599c).
- **NamusKitMedia:** a video whose file claims an impossibly long running time no longer closes the app while it reads
  the video, makes its preview picture or prepares it to send: one that claims to run longer than a year is refused as
  unreadable when its details are read, it's transcoded or a poster frame is taken (527d78ebf, 30b4a7106).
- **NamusKitMedia:** a video transcode cancelled after its frames were written, while the new file's details were
  being read, ends as cancelled and leaves no new file, instead of finishing and moving the file into place
  (0126d19bc).
- **NamusKitNotifications:** `MuteList`'s documentation recommends one store, protected until the first unlock, and says
  that mutes can't be read before it (46dc02ae3).
- **NamusKitSafety:** erasing data no longer stalls on check-ins a newer app version saved when the timer has no
  escalation scheduler: they're forgotten unread, and the wipe completes (ec1b1ba3e).
- **NamusKitAI:** `PromptTemplate`'s cap of 31 scalars per character also holds where removing a hidden control
  character joins the marks on either side of it, so no value can hide length in one long character (ab0438fa0).
- **NamusKitPurchases:** a purchase that arrives while the app is still handling another unlocks at once instead of
  waiting; purchases are still handled one at a time, in the order they came (d9a47088a).
- **NamusKitPlaces:** `ScriptedLocationSource` no longer hangs when a task reading its locations is cancelled while a
  change goes out, and every stream still gets the changes in the order they were made (7189f1293).
- **NamusKitListings:** an offer withdrawn while offline no longer blocks a new offer on the same listing once the phone
  is back online; an offer from someone whose clock runs a few minutes ahead shows its answer buttons as soon as they're
  allowed; and a listing's sponsored mark shows when its paid placement starts, without a refresh (4ff10d706,
  77c5f0d41).
- **NamusKitUI:** a cart line whose earlier price came through a floating-point value no longer says its price went up
  or dropped while showing the same price (eb30ac484).
- **NamusKitUI:** choosing a language in the voice search overlay runs that language only, and nothing runs if it's no
  longer offered (c97022045).
- **NamusKitUI:** a save toggle drawn as a symbol, such as a heart or a star, bounces only when the person taps it, not
  when the app fills it in, for example as saved items load (8f7297673).
- **NamusKitUI:** a countdown button such as Resend code finishes what was tapped even if the person leaves the screen
  while it works; before, leaving could cancel it, and the code might not go (9c376c911).
- **NamusKitUI:** `QuotaMeter` shows a renewal more than a day away as its date, such as "Renews on 5 Jan", in place of
  a clock to the second such as 719:59:59, and counts down only in the last day; `Quota.limited` gains `endDate`, shown
  as "Valid till 5 Jan" (0c3cd6768).
- **NamusKitUI:** `FilterSheet`'s Clear All clears only the facets the sheet shows, and a sheet of one facet shows no
  two-pane rail (dedf9e092).
- **NamusKitUI:** a `PhotoSlotGrid` with a large maximum, such as 20, ends at its add slot in place of rows of empty
  slots (bbbde613c).
- **NamusKitUI:** in a row of suggestion chips, VoiceOver's focus stays on a suggestion as the suggestions change, such
  as the quick replies after each message; before, it stayed on a position whose words had silently changed (27a00629e).
- **NamusKitUI:** applying or removing an offer in a `PromotionList` finishes even if the person leaves the list; a
  failure is still logged, and isn't announced over another screen (a48cffaf7).
- **NamusKitUI:** `ProductCard`'s plus button can be reached by VoiceOver, Voice Control ("Tap Add to Cart") and Full
  Keyboard Access as a button of its own, reads "In progress" while the app updates the cart, and the card no longer
  offers a second "Add to Cart" among its VoiceOver actions (02bd00c89).
- **NamusKitUI:** a verification kind given twice to a request row, profile card or profile tile shows once (6c3225348).
- **NamusKitUI:** in a photo carousel, after leaving a zoomed photo with the page dots, the next photo can be swiped
  again (c332ace76).
- **NamusKitUI:** a `Bubble` offers Reply once, where VoiceOver reads it, on a poll, voice message or file; a poll
  offered it twice (079ff6dba).
- **NamusKitUI:** a `SharedContactCard` holds controls only while it offers actions, so a person's own card, or one with
  no actions, reads as one item with its time, Try Again and Reply (35add3d1b).
- **NamusKitUI:** an action bar whose summary, such as a price, the app hides behind a condition gives its buttons the
  bar's full width, as a bar with no summary does (eef66d840).
- **NamusKitUI:** a person's safety menu no longer shows a stray divider above Report and Block when the app hides its
  own actions behind a condition (eef66d840).
- **NamusKitUI:** in a list where people choose rows while editing, the rows they tap are selected and reach the app,
  and those the app already holds show as chosen; before, nothing was selected (83153dca3).
- **NamusKitUI:** `BidPanel` takes a bid equal to the minimum when the two amounts differ only by rounding (39915b4be).
- **NamusKitUI:** adding a bundle of items to the cart finishes even if the person leaves the screen while it's adding,
  and never adds the bundle twice (403b08ac8).
- **NamusKitUI:** after Change on a delivery check, when the app switches to another saved address and back, the first
  address shows its delivery answer again instead of asking for the check again (52a9ae80c).
- **NamusKitUI:** `CouponField` tells VoiceOver when the app turns an applied code into a refused one outside a check,
  such as when a cart falls below the code's minimum: the kit's reason is announced once, or VoiceOver moves to the
  app's own message, and no haptic plays (c09f70597).
- **NamusKitUI:** at the largest accessibility text sizes on an iPhone, components no longer cut off or overlap their
  words. A sort menu's order goes under its symbol, a find bar's position goes above its buttons where they don't fit
  side by side (below the accessibility sizes both stay on the field's row, in every language), a recording bar's top
  line stacks, an action bar's buttons each take a row, a toast wraps its words and a link card's title shows whole. A
  searchable list's title and search, a sheet's header and the top bar over a call or other media scroll instead of
  being cut off (b07ef9025, afe5d233c, 0c6de072b, 9dda17356, 974e1ebb9, 59bab00e4, a2a354287, b9582782d, 14d5297a7,
  ebf83ab11, 766bf1cae, 89604bc4f).
- **NamusKitUI:** at accessibility text sizes, a place picker's search row (`PlacePickerTemplate`) scrolls with its
  places instead of staying pinned above them; at regular sizes it stays pinned, as before. At every size, the panel of
  places leaves the map enough room for its recentre button (2b8814bc5).
- **NamusKitUI:** Hindi, Tamil and Telugu marks above and below the line keep their room as the text grows, in badges,
  notices, symbols, stacked lines, swatch tiles and review headers (dc6850863, 2e11b4f91, 13500e94d, 7189d4d2f,
  192488989, 7e30cd99e).
- **NamusKitUI:** a rating control's stars stop growing at the second accessibility text size, so all five fit on a
  phone (f25c14144).
- **NamusKitUI:** a sheet with no bar draws its content (14d5297a7).
- **NamusKitUI:** a conversation knows it's at its newest message when its whole timeline fits above the composer, and
  under a banner or the top bars too: on iOS its jump button no longer shows there, and on the Mac, under a banner, it
  no longer writes `keptToNewest` to the log on every layout (4ef465bcf, 6235713ad).
- **NamusKitUI:** a call's notices keep their room, so its controls show whole at large text sizes (25f6d5672).
- **NamusKitChatUI:** when two people's messages in one conversation share an identifier, both show, and each is edited
  and removed on its own; a reply quotes the first in history of the messages with the identifier it names (9348122de).
- **NamusKitChatsUI:** an unnamed group of more than four people is titled with its first four names and how many
  others, instead of as if it had four, and with one more, "and 1 other", in every language the kits ship (b7c820bc3).
- **NamusKitChatsUI:** a contact without a photo has the same avatar colour in the chat list as in the conversation and
  on other screens (1b0512f2b).
- **NamusKitPlacesUI:** stopping a live location share while its extension sends its first update sends one end, the
  longer share's, not two (55daa93bb).
- **NamusKitPlacesUI:** `NearbyChannelsModel.requestPermission()` returns once the channels are found, after one search.
  Before, the granted permission also reached the permission the model follows, whose second search dropped the first
  one's location. A permission that changes while the channels are being found no longer starts the search over either
  (612eae9ba).
- **NamusKitApp:** `AppModel.stop()` waits for a module whose start ran past its time limit and ended while the app was
  stopping, so it returns only once that module has stopped too; before, that module was stopped after `stop()` had
  returned (27b05f15e).
- **NamusKitCoreTesting:** `FaultInjectingFileStore` and `FaultInjectingSecretStore` count a call once it returns,
  failed calls included, so a test that waits for a count, for example with `eventually`, then finds what those calls
  wrote in the store underneath. Before, a call was counted as it began, so a test that read the store right after
  waiting for a count could still find it as it was before the call (d894ef553).
- **Hindi, Tamil and Telugu:** 281 translations in NamusKitUI, NamusKitApp, NamusKitCallsUI, NamusKitChatsUI,
  NamusKitContactsUI, NamusKitListingsUI, NamusKitPlacesUI, NamusKitRenderer and NamusKitSettingsUI are corrected for
  meaning, natural wording and spelling, such as Hindi's एँ ending, Tamil case endings joined to the name or number
  before them, Telugu's లో joined to the number before it, and Telugu's ళ్ల (d7fab4af9, 284363384, 3a7765c4f,
  6ee5caa49).
- **The repository:** the documentation website builds again: its landing page lists only the kits that are library
  products in `Package.swift`, so the component gallery and the UI tests' harness no longer stop the build (65a9f8909).

### Known issues

- **NamusKitUI:** on an iPhone, a conversation (`ConversationTemplate`) can open, or rest after a message is sent, with
  its newest message about the composer's height above the composer. It happens most when the messages only just fill
  the screen. No message is hidden.

[Unreleased]: https://github.com/noidme-git/NamusKit/compare/0.1.0...HEAD
[0.1.0]: https://github.com/noidme-git/NamusKit/releases/tag/0.1.0
