# Relay vectors

What the kits make for the inputs a relay also handles, so a relay's own tests can check that it does the same. The
kits' tests write these files and check them on every run; a relay's tests only read them. The data is neutral:
everyday or made-up words, never a person's name, an app's text, or a real key or address. Keys are test keys, made
from a seed, and hosts sit under the example domains.

## An area's file

Each area is one file, `<area>.json`, in JSON Lines: one case a line, in UTF-8, ending with a line break.

```json
{"expect":{"folded":"cafe"},"input":{"text":"Café"},"name":"latin-accents","v":1}
```

- `v` is the line's format, 1.
- `name` names the case, once in its area, in lowercase words joined by hyphens.
- `input` is what goes in, and `expect` is what the kit makes of it, each an object the area defines.

The keys are sorted and nothing is escaped that needn't be, so a file changes only when a case does. Characters are
written as themselves, the invisible ones too (joiners, direction marks, variation selectors): read them by code point.

| Area | Made by | `input` | `expect` |
|---|---|---|---|
| `blossom-auth` | NamusKitNostr's `BlossomClient`, signing with a test key (`BlossomAuthVectorTests`) | `action` (`upload` or `delete`), `author` (a public key in hex), `createdAt` and `lifetimeSeconds` (whole seconds), `server` (a URL), `sha256` (the blob's) | `authorization`: the `Authorization` header's value, `Nostr ` and the event's JSON in base64; `event`: that event, kind 24242 with its `t`, `x`, `expiration` and `server` tags. Check its `id` and `sig`; a signature is never made again to compare |
| `deletions` | NamusKitNostr's deletion requests, NIP-09 (`DeletionVectorTests`) | `author`, `createdAt`, `ids`, `kinds`, `addresses`, `reason` | `event`: the unsigned request, with its `id`, and `targets`: the `ids` and `addresses` read back from it; or `refused`: `true`, for a request whose event, an `e` tag per ID, an `a` per address and a `k` per kind, a relay refuses |
| `fold` | NamusKitCore's fold, with no locale (`FoldVectorTests`) | `text` | `folded`: the text folded |
| `catalogue` | NamusKitModeration's catalogue document, read with the kit's default limits: 64 reasons, 16 clocks, titles of 120 characters, summaries of 400 and contact fields of 254, counted as extended grapheme clusters (`CatalogueVectorTests`) | `document`: its text; `languages`: the person's; `required`: the app's reasons | `error`, or `language`: the one picked, and `kinds`: each kind's `first` and `groups` of reasons |
| `tickets` | NamusKitModeration's ticket numbers, state map and record digests (`TicketVectorTests`) | `rule`, and what it takes: `reportID`, `text`, `from` and `to`, or `report`, whose subject's identifiers the record leaves out | `number` (null for none), `allowed`, or the `record` and its `digest` |
| `ticket-updates` | NamusKitModerationNostr's `TicketUpdateCoding`, the operator's word on a ticket (`TicketUpdateVectorTests`) | the update in plain fields: the operator's `author` key, the reporter's `recipient` key, the `text`, the `ticket` number, its `state`, its `date`, `due` and `digest`, and any `decision` (`outcome`, `decided`, `automated`, its `reasons` and its `appeal`'s `state`, `until` and `route`) | `rumor`: the private chat message (NIP-17, kind 14) the kit writes, which reads back as the same update |
| `report-rumors` | NamusKitModerationNostr's report as it goes privately to the operator: the rumor (NIP-56, kind 1984) its gift wrap holds (`ReportRumorVectorTests`) | `rumor`: the unsigned event | what the operator's intake reads from it: the `report` identifier, its `ticket` number and the `digest` of its record, the `reason` and NIP-56 `category`, the `subject` (its `kind`, the `person` by key, and the item's `address`, the message's `event` or the photo's `sha256`, with a photo's holder, an item's `address` or an `event`, and its `server` when known), the `details` and `createdAt`, `onBehalf` and `contact` when given, the `links` and each piece of `evidence` (`kind`, `id`, `proof` in base64, `url`), written from the report the person filed |
| `reports` | NamusKitNostr's `ReportEvent` (`ReportEventVectorTests`) | `event`: a signed event | `report`: its `target` (its `type`, `person`, `event`, `address` or `blob`; the `person` reported; and the type's `event`, `address`, `sha256` and `server`, a blob's `event` or `address` naming what holds it), `category`, `comment` and other `tags` (NIP-56); or `refused` |
| `labels` | NamusKitNostr's `LabelEvent`, self-labels and content warnings (`LabelVectorTests`) | `event`: a signed event | for a label event: its `labels` (`namespace`, `value`), `targets` (`type`, `value`), `comment` and other `tags` (NIP-32), or `refused`; for any other event: its `selfLabels`, and its `contentWarning` (NIP-36) with any `reason` |
| `lists` | NamusKitNostr's `ListEvent`, the mute list (kind 10000) and a set's `d` tag (`ListVectorTests`) | `event`: a signed event | `identifier`: the first `d` tag's value, when that tag holds one value; `publicItems`: each other tag in order, as its `type` (`person`, `event`, `address`, `topic` or `word`) and `value` when it's exactly that item's tag (NIP-51: `p`, `e`, `a`, `t` or `word` and one value naming it, written as the kit writes it), or `other` and its `tag` as it is |
| `proof-of-work` | NamusKitNostr's proof of work, NIP-13 (`ProofOfWorkVectorTests`) | `id`, or `event`: the five fields its ID covers | `leadingZeroBits` the ID begins with; for an event also its `id`, the target its first nonce tag commits in decimal digits alone (`committed`, left out when there's none) and its `credit`, the lower of the two |
| `reasons` | NamusKitNostr's reading of a relay's answer, `prefix: words [ruleid@field retry=N]` (`ReasonVectorTests`) | `message`, and `held`, the plan's held pattern (`code`, `wordsPrefix`), when it has one | the `code`, the `words`, the `rule`, its `field`, the `retryAfter` in whole seconds, from 1 to 2^31 − 1 with no leading zero (brackets with any other wait are words), and whether the rule is a quota (`limitReached`), each left out when the message has none; and the `meaning`, as the kit's `RelayReason.Meaning` names it. Each message is its parts put back together |
| `relay-information` | NamusKitNostr's reading of a relay's information document, NIP-11 (`RelayInformationVectorTests`) | `document`: the document | `limitation`: the limits the kit keeps to, written back in the document's fields, each one not published at its fallback, or left out where the kit assumes none (the message length, the default limit, tags, content length, work, write buckets and dates); `supported_nips`: the NIPs it takes, in order |
| `store-rules` | NamusKitNostr's in-memory relay, keeping and answering as NIP-01, NIP-09 and NIP-40 say, in the words relays commonly use (`StoreRuleVectorTests`) | `steps`: each a signed `event` and the relay's date as it arrives, `receivedAt`, in seconds; `readAt`, the date the relay is read at | `answers`: for each event, whether the relay says OK (`accepted`) and its `message`; `stored`: the IDs it keeps at `readAt`, newest first and of one date the lower ID first. Dates start at 1 January 2026, and test keys sign with a fixed auxiliary randomness: a relay that can't set its clock moves every date by one amount and signs again with its own keys |
| `vanish` | NamusKitNostr's requests to vanish, NIP-62 (`VanishVectorTests`) | `author`, `createdAt`, `everywhere`, `relays`, `reason` | `event`: the unsigned request, with its `id`; or `refused`: `true`, for one that names no relay, or a web page's address rather than a relay's. A relay's tests play `wss://relay.example.com` |

An event's keys come from fixed test seeds and its signature from BIP-340 with no auxiliary randomness, so its line
repeats byte for byte and a relay can verify it. `refused` names what the kit throws: `unexpected-kind`,
`malformed-event`, `invalid-key` or `invalid-event-id`.

## The manifest

`MANIFEST.json` lists every area, with its file's SHA-256 (lowercase hex), its count of cases, and the system that
made it, for example:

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

```sh
Tools/relay-vectors/run.sh                       # takes swift test's options, such as --scratch-path
SWIFT="xcrun swift" Tools/relay-vectors/run.sh   # with Xcode's toolchain
```

It runs every suite whose name ends in `VectorTests` with `NAMUSKIT_WRITE_RELAY_VECTORS=1`, the only way a run
writes the files, then rewrites the manifest. Review what changed before committing it: a change here is a change a
relay has to make too.

Some areas come from Foundation, the fold among them, and a new system can change what Foundation makes. Make the
files on the oldest system the kits support. On a system whose Foundation makes other bytes, the area's suite fails
and names the cases; the manifest says which system made the committed ones.

## The relay side

A relay's tests read these files, check each one against the manifest, and run every case through the relay's own
code. They never write here: what a relay must do changes in the kit first, then the files, then the relay.
