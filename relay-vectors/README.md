# Relay vectors

What the kits make for the inputs a relay also handles, so a relay's own tests can check that it does the same. The
kits' tests write these files and check them on every run; a relay's tests only read them. The data is neutral:
everyday or made-up words, never a person's name, an app's text, a key anyone uses or a real address. Keys are test
keys that nothing else holds, made from a seed or from an area's own words, and hosts sit under the example domains.

## An area's file

Each area is one file, `<area>.json`, in JSON Lines: one case a line, in UTF-8, ending with a line break.

```json
{"expect":{"folded":"cafe"},"input":{"text":"Café"},"name":"latin-accents","v":1}
```

- `v` is the line's format, 1.
- `name` names the case, once in its area, in lowercase letters and digits in words joined by hyphens; the kits'
  check refuses any other name.
- `input` is what goes in, and `expect` is what the kit makes of it, each an object the area defines.

The keys are sorted and nothing is escaped that needn't be, so a file changes only when a case does. Characters are
written as themselves, the invisible ones too (joiners, direction marks, variation selectors): read them by code point.
Bytes are written in lowercase hex.

| Area | Made by | `input` | `expect` |
|---|---|---|---|
| `area-tags` | NamusKitPlacesNostr's `AreaEventMapping`, for a feed whose codec writes no tags of its own (`AreaTagVectorTests`) | `operation`, and for `tags`: `cell`, `shortest` and `longest` (its chain's lengths), `topics`, `labels`, `namespace` (the labels'), and `key` and `expiration` (whole seconds) when the post has them; `filters`: `cells` (the cover's, in its order, none for everywhere), `kinds`, `topics`, `labels`, `maximumValuesPerFilter`, and `authors` (public keys in hex), `since` and `until` (whole seconds) and `limit` when the read sets them | `tags`: the event's tags in order, each as its fields; or `filters`: the filters in order, each as a `REQ` message carries it, its lists sorted |
| `area-watch` | NamusKitPlacesNostr's `AreaWatchRegistrar`, on a matcher whose watches are at `/watch/v1/` (`AreaWatchVectorTests`) | `operation` (`register` or `unregister`) and `id`; for `register` also `cells` (the cover's, in its order), `topics`, `labels`, `labelNamespace`, `kinds`, `quietPeriodSeconds`, `lifetimeSeconds`, `now` (whole seconds since 1970) and `pass` (the sealed push pass, in base64) | `method`, `path` (percent-encoded, the ID one segment), and for a registration `contentType` and `body`, the JSON exactly as sent; or `refused`: `true`, for a registration the kit refuses and sends nothing for |
| `attest-client-data` | NamusKitNostr's `RelayCredential.attested`, over a fake App Attest device (`AttestationVectorTests`) | One login: `label`, `tagName`, `relay` (its URL as the login's `relay` tag holds it), `challenge`, `loginKey` (the login's public key in hex), `keyID` (as App Attest gave it, in standard base64), `assertion` (what App Attest made, in hex), and while the relay doesn't know the key `attestation` (in hex) | `assertionClientData`: its fields one a line, `label`, `assertion`, `relay`, `challenge` and `loginKey`, with no line break at the end; `assertionClientDataHash`: its SHA-256 in hex, which App Attest signs over; while there's an attestation, `attestationClientData`, its fields `label`, `attestation`, `relay` and the key ID as the tags spell it, and `attestationClientDataHash`; `tags`: the login's proof tags, `[tagName, "assertion", keyID, assertion]`, then while there's an attestation `[tagName, "attestation", keyID, attestation]`, the key ID and objects in unpadded base64url (App Attest's 32-byte key ID is 43 characters). The objects are made-up bytes: a relay checks a real one with Apple's certificates and the key it keeps |
| `blossom-auth` | NamusKitNostr's `BlossomClient`, signing with a test key (`BlossomAuthVectorTests`) | `action` (`upload` or `delete`), `author` (a public key in hex), `createdAt` and `lifetimeSeconds` (whole seconds), `server` (a URL), `sha256` (the blob's) | `authorization`: the `Authorization` header's value, `Nostr ` and the event's JSON in base64; `event`: that event, kind 24242 with its `t`, `x`, `expiration` and `server` tags. Check its `id` and `sig`; a signature is never made again to compare |
| `catalogue` | NamusKitModeration's catalogue document, read with the kit's default limits: 64 reasons, 16 clocks, titles of 120 characters, summaries of 400 and contact fields of 254, counted as extended grapheme clusters (`CatalogueVectorTests`) | `document`: its text; `languages`: the person's; `required`: the app's reasons | `error`, or `language`: the one picked, and `kinds`: each kind's `first` and `groups` of reasons |
| `deletions` | NamusKitNostr's deletion requests, NIP-09 (`DeletionVectorTests`) | `author`, `createdAt`, `ids`, `kinds`, `addresses`, `reason` | `event`: the unsigned request, with its `id`, and `targets`: the `ids` and `addresses` read back from it; or `refused`: `true`, for a request whose event, an `e` tag per ID, an `a` per address and a `k` per kind, a relay refuses |
| `fold` | NamusKitCore's fold, with no locale (`FoldVectorTests`) | `text` | `folded`: the text folded |
| `geohash` | NamusKitPlaces' `Geohash` (`GeohashVectorTests`) | `operation`, and for `encode`: `latitude`, `longitude`, `length`; `bounds`, `neighbors`: `cell`; `chain`: `cell`, `shortest`, `longest`; `covering`: `latitude`, `longitude`, `radiusMeters`, `length`, `limit` | `cell`; `south`, `north`, `west`, `east`; or `cells` in order, null for a covering past its limit |
| `http-auth` | NamusKitNostr's `HTTPAuthorization`, NIP-98, signing with a test key (`HTTPAuthVectorTests`) | `author` (a public key in hex), `createdAt` (whole seconds), `method`, `url`, and `body` (UTF-8 text) when the request has one | `authorization`: the `Authorization` header's value, `Nostr ` and the event's JSON in base64; `event`: that event, kind 27235 with no content, its `u` tag (the URL as sent, its path's percent-encoding kept, without its fragment), its `method` tag and, for a body that isn't empty, its `payload` tag (the body's SHA-256 in lowercase hex). Check its `id` and `sig`; a signature is never made again to compare |
| `labels` | NamusKitNostr's `LabelEvent`, self-labels and content warnings (`LabelVectorTests`) | `event`: a signed event | for a label event: its `labels` (`namespace`, `value`), `targets` (`type`, `value`), `comment` and other `tags` (NIP-32), or `refused`; for any other event: its `selfLabels`, and its `contentWarning` (NIP-36) with any `reason` |
| `listing-events` | NamusKitListingsNostr's `NostrListingService` as it posts, sells and deletes a listing, and its codec over NamusKitPlacesNostr's `AreaEventMapping` reading each event back (`ListingEventVectorTests`) | `event`: an unsigned event with its `id`: a classified listing (kind 30402) or a deletion (kind 5) the service sends, or the first listing's event with one thing changed, as the case's name says | `listing`: what the kit reads it as, its `address`, `category`, `state` (`live` or `closed`), `title`, `price` (`amount` and `upTo` in decimal digits, `currency`, `period`, `negotiable`), `photos`, `cells` (coarsest first), `topics` and `expiration` (whole seconds); `deletes`: the addresses a deletion takes down; or `refused`: `true`, for an event the kit doesn't read as a listing |
| `listing-reasons` | NamusKitListingsNostr's `NostrListingService`, posting a listing to a relay that answers with the case's message (`ListingReasonVectorTests`) | `message`: the relay's answer to the listing's event | `state`: the listing's, `live`, or `inReview` when the relay holds it; or `error`: the kit's `ListingsError` case, with an invalid listing's `fields`, the listing's fields the rule's `@field` carries (`title`, `details`, `price`, `photos`, `locality` or `category`; none for a field a person doesn't fill in, such as the key `d`), and their `codes`, and a rate limit's `retryAfter` in whole seconds |
| `lists` | NamusKitNostr's `ListEvent`, the mute list (kind 10000) and a set's `d` tag (`ListVectorTests`) | `event`: a signed event | `identifier`: the first `d` tag's value, when that tag holds one value; `publicItems`: each other tag in order, as its `type` (`person`, `event`, `address`, `topic` or `word`) and `value` when it's exactly that item's tag (NIP-51: `p`, `e`, `a`, `t` or `word` and one value naming it, written as the kit writes it), or `other` and its `tag` as it is |
| `proof-of-work` | NamusKitNostr's proof of work, NIP-13 (`ProofOfWorkVectorTests`) | `id`, or `event`: the five fields its ID covers | `leadingZeroBits` the ID begins with; for an event also its `id`, the target its first nonce tag commits in decimal digits alone (`committed`, left out when there's none) and its `credit`, the lower of the two |
| `push-envelope` | NamusKitNotifications' push relay format (`PushEnvelopeVectorTests`) | `serverKeyID`, `serverPrivateKey`, `requestLabel`, `answerLabel`, `ephemeralPrivateKey`, `requestID`, `request` (JSON text), `answer` (JSON text), `answerNonce` | `envelope`: the request sealed; `answerKey`: its context's export; `sealedAnswer`: the answer sealed under that key and the nonce, the request ID its associated data |
| `push-passes` | NamusKitNotifications' push passes, the requests that set an install's lines, and a push through the public pass (`PushPassVectorTests`) | `kind` `pass`: `serverKeyID`, `serverPrivateKey`, `passLabel`, `ephemeralPrivateKey`, `classes`, `madeAt`, `softEnd`, `audience`, `installKey`, `voipToken`, `alertToken`; `kind` `public-pass`: the same, with `boundKey` and `appID` (as text) for `voipToken`; `kind` `set`: `installPrivateKey`, `installKey`, `linesLabel`, `requestID`, `time`, `lineLife`, `notBefore` (left out for none), `entries` (each `audience` and `deny`); `kind` `push`: `pass` (the `public-pass` case's), `template`, `proof`, `requestID`, `time` | a pass or a public pass: `sealed`, the pass; `plaintext`, what's inside it; `entryKey`, its audience's line key. A set: `request`, as a relay gets it without its `sig`, which CryptoKit makes afresh each time; `message`, what the signature covers, for the relay to sign with the install key and check. A push: `request`, as a relay gets it |
| `reasons` | NamusKitNostr's reading of a relay's answer, `prefix: words [ruleid@field retry=N]` (`ReasonVectorTests`) | `message`, and `held`, the plan's held pattern (`code`, `wordsPrefix`), when it has one | the `code`, the `words`, the `rule`, its `field`, the `retryAfter` in whole seconds, from 1 to 2^31 − 1 with no leading zero (brackets with any other wait are words), and whether the rule is a quota (`limitReached`), each left out when the message has none; and the `meaning`, as the kit's `RelayReason.Meaning` names it. Each message is its parts put back together |
| `relay-information` | NamusKitNostr's reading of a relay's information document, NIP-11 (`RelayInformationVectorTests`) | `document`: the document | `limitation`: the limits the kit keeps to, written back in the document's fields, each one not published at its fallback, or left out where the kit assumes none (the message length, the default limit, tags, content length, work, write buckets and dates); `supported_nips`: the NIPs it takes, in order |
| `report-rumors` | NamusKitModerationNostr's report as it goes privately to the operator: the rumor (NIP-56, kind 1984) its gift wrap holds (`ReportRumorVectorTests`) | `rumor`: the unsigned event | what the operator's intake reads from it: the `report` identifier, its `ticket` number and the `digest` of its record, the `reason` and NIP-56 `category`, the `subject` (its `kind`, the `person` by key, and the item's `address`, the message's `event` or the photo's `sha256`, with a photo's holder, an item's `address` or an `event`, and its `server` when known), the `details` and `createdAt`, `onBehalf` and `contact` when given, the `links` and each piece of `evidence` (`kind`, `id`, `proof` in base64, `url`), written from the report the person filed |
| `reports` | NamusKitNostr's `ReportEvent` (`ReportEventVectorTests`) | `event`: a signed event | `report`: its `target` (its `type`, `person`, `event`, `address` or `blob`; the `person` reported; and the type's `event`, `address`, `sha256` and `server`, a blob's `event` or `address` naming what holds it), `category`, `comment` and other `tags` (NIP-56); or `refused` |
| `store-rules` | NamusKitNostr's in-memory relay, keeping and answering as NIP-01, NIP-09 and NIP-40 say, in the words relays commonly use (`StoreRuleVectorTests`) | `steps`: each a signed `event` and the relay's date as it arrives, `receivedAt`, in seconds; `readAt`, the date the relay is read at | `answers`: for each event, whether the relay says OK (`accepted`) and its `message`; `stored`: the IDs it keeps at `readAt`, newest first and of one date the lower ID first. Dates start at 1 January 2026, and test keys sign with a fixed auxiliary randomness: a relay that can't set its clock moves every date by one amount and signs again with its own keys |
| `text-screen` | NamusKitModeration's text screen (`TextScreenVectorTests`) | `document`: a text screen document's bytes, as a string; `text` when it's screened | `findings`: each `detector`, `class` and `span`, Unicode-scalar offsets into `text`, the end excluded; or `error`: the refused document's `path` and `problem` |
| `ticket-updates` | NamusKitModerationNostr's `TicketUpdateCoding`, the operator's word on a ticket (`TicketUpdateVectorTests`) | the update in plain fields: the operator's `author` key, the reporter's `recipient` key, the `text`, the `ticket` number, its `state`, its `date`, `due` and `digest`, and any `decision` (`outcome`, `decided`, `automated`, its `reasons` and its `appeal`'s `state`, `until` and `route`) | `rumor`: the private chat message (NIP-17, kind 14) the kit writes, which reads back as the same update |
| `tickets` | NamusKitModeration's ticket numbers, state map and record digests (`TicketVectorTests`) | `rule`, and what it takes: `reportID`, `text`, `from` and `to`, or `report`, whose subject's identifiers the record leaves out | `number` (null for none), `allowed`, or the `record` and its `digest` |
| `tokens` | NamusKitSearch's tokenizer (`TokenVectorTests`) | `text` | `tokens`: the words and emoji in `text`, in order, each with its `key`, the token folded as `fold` folds, without the spaces, controls and ASCII other than a-z and 0-9 that a compatibility form can bring (`⑴` folds to `(1)`, and its key is `1`), and where it is: `start` and `end`, offsets in UTF-8 bytes, the end left out |
| `vanish` | NamusKitNostr's requests to vanish, NIP-62 (`VanishVectorTests`) | `author`, `createdAt`, `everywhere`, `relays`, `reason` | `event`: the unsigned request, with its `id`; or `refused`: `true`, for one that names no relay, or a web page's address rather than a relay's. A relay's tests play `wss://relay.example.com` |

An event's keys come from fixed test seeds and its signature from BIP-340 with no auxiliary randomness, so its line
repeats byte for byte and a relay can verify it. `refused` names what the kit throws: `unexpected-kind`,
`malformed-event`, `invalid-key` or `invalid-event-id`.

In `area-tags`, a post carries its key's `d` first when it's replaceable, then a `g` for each cell of its chain,
coarsest first, a `t` for each topic, the labels' `L` and an `l` for each label under it, and its `expiration` when it
has one. A read's filters together ask for what one filter would; each holds at most `maximumValuesPerFilter` values
across its kinds, authors and tags, and the first hold the cells the cover lists first. A read that asks for labels
asks for their namespace as `#L` too, `ugc` in every case, so the same label under another namespace isn't read. The
list may be longer than a relay's `max_filters`: send it over as many requests as that needs.

In `area-watch`, a registration's body holds `cells`, `expires` (whole seconds since 1970: `now` and the lifetime,
rounded down, at most 30 days on), `kinds`, `labelNamespace`, `labels`, `pass`, `quietPeriodSeconds` (the least time
between two alerts, no longer than the lifetime) and `topics`, its keys sorted, and each list sorted but the cells,
which keep the cover's order; the cells, the kinds and the pass are never empty. A matcher takes an `expires` up to 30
days past its own time and the skew it allows a credential's date (NIP-98 suggests a minute), as the device's clock may
run ahead of its own. A post is what a watch asks for when it's filed in one of its cells, is of one of its kinds, and
has one of its topics and one of its labels under its namespace, where no topics or no labels take any. Each request
carries an `http-auth` credential by the watches' owner, who alone may change or remove them. A matcher keeps each watch
under its owner's key and its ID, so two owners' IDs never collide, and answers another key's request for an ID as it
would for a watch it doesn't have. It answers `2xx` when it's done, `400` for a body it can't take, `401` for a
credential missing or wrong, `403` for an owner it refuses, `404` for a watch it doesn't have (a removal of one is
done), `413` for a body too large, and `429` with a `Retry-After` to ask for a wait.

In `geohash`, neighbours run north, north-east, east, south-east, south, south-west, west, north-west, leaving out any
across a pole. A covering holds the cells whose nearest point is within the radius and a metre more, measured on a
sphere of 6,371,008.8 m: the centre's cell first, then each cell's neighbours in that order, breadth-first.

In `store-rules`, an event that expires once it's kept stays kept, as NIP-40 lets a relay keep it until it deletes it in
its own time; the in-memory relay never deletes one. A case read at or after an event's expiry still finds it kept, and
a version that has expired still keeps out an older version of its address, refused as replaced. Readers drop an expired
event themselves (NIP-40). The relay harness, `relay/harness`, holds strfry to these cases, each replayed on a relay of
its own, where the expiring event is the one written last, which strfry's sweep of expired events never deletes.

Offsets in UTF-8 bytes slice the text as a relay holds it, as bytes, with no conversion: in `"Fenré 🌧"`, `🌧` is
`{"end":11,"key":"🌧","start":7}`.

## The manifest

`MANIFEST.json` lists every area, with its file's SHA-256 (lowercase hex), its count of cases, and the system that
last changed the file: a run that leaves a file as it was keeps the system recorded for it, so adding an area changes
only that area's lines. For example:

```json
{
  "areas": {
    "fold": {
      "cases": 41,
      "madeOn": "macOS 26.0 (25A354)",
      "sha256": "…"
    }
  },
  "v": 1
}
```

NamusKitCore's `RelayVectorManifestTests` checks on every run that the manifest describes the files: no file missing
from it, none with another SHA-256 or count.

## Adding an area

1. In the test target of the kit that owns the area, add one suite named `<Area>VectorTests`, such as
   `TokenVectorTests`, linking NamusKitCoreTesting. It makes each case's `expect` with the kit's own code and calls
   `RelayVectors.check(area:_:)`, which fails when the committed file is missing or differs, naming the cases.
2. Run `Tools/relay-vectors/run.sh`, which writes the area's file and the manifest.
3. Add the area to the table above, and commit the file, the manifest and the suite together.

## Making the files again

`Tools/relay-vectors/run.sh` takes `swift test`'s options, such as `--scratch-path`, and with `SWIFT="xcrun swift"`
it runs on Xcode's toolchain:

```sh
Tools/relay-vectors/run.sh
SWIFT="xcrun swift" Tools/relay-vectors/run.sh
```

It runs every suite whose name ends in `VectorTests` with `NAMUSKIT_WRITE_RELAY_VECTORS=1`, the only way a run
writes the files, then rewrites the manifest. Review what changed before committing it: a change here is a change a
relay has to make too.

Some areas come from Foundation, the fold among them, and a new system can change what Foundation makes. Make the
files on the oldest system the kits support. On a system whose Foundation makes other bytes, the area's suite fails
and names the cases; the manifest says which system last changed each committed file.

## The relay side

A relay's tests read these files, check each one against the manifest, and run every case through the relay's own
code. They never write here: what a relay must do changes in the kit first, then the files, then the relay.
