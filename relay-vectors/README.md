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
| `area-tags` | NamusKitPlacesNostr's `AreaEventMapping`, for a feed whose codec writes no tags of its own (`AreaTagVectorTests`) | `operation`, and for `tags`: `cell`, `shortest` and `longest` (its chain's lengths), `topics`, `labels`, `namespace` (the labels'), and `key` and `expiration` (whole seconds) when the post has them; `filters`: `cells` (the cover's, in its order, none for everywhere), `kinds`, `topics`, `labels`, `maximumValuesPerFilter`, and `authors` (public keys in hex), `since` and `until` (whole seconds) and `limit` when the read sets them | `tags`: the event's tags in order, each as its fields; or `filters`: the filters in order, each as a `REQ` message carries it, its lists sorted |
| `blossom-auth` | NamusKitNostr's `BlossomClient`, signing with a test key (`BlossomAuthVectorTests`) | `action` (`upload` or `delete`), `author` (a public key in hex), `createdAt` and `lifetimeSeconds` (whole seconds), `server` (a URL), `sha256` (the blob's) | `authorization`: the `Authorization` header's value, `Nostr ` and the event's JSON in base64; `event`: that event, kind 24242 with its `t`, `x`, `expiration` and `server` tags. Check its `id` and `sig`; a signature is never made again to compare |
| `fold` | NamusKitCore's fold, with no locale (`FoldVectorTests`) | `text` | `folded`: the text folded |
| `geohash` | NamusKitPlaces' `Geohash` (`GeohashVectorTests`) | `operation`, and for `encode`: `latitude`, `longitude`, `length`; `bounds`, `neighbors`: `cell`; `chain`: `cell`, `shortest`, `longest`; `covering`: `latitude`, `longitude`, `radiusMeters`, `length`, `limit` | `cell`; `south`, `north`, `west`, `east`; or `cells` in order, null for a covering past its limit |

In `area-tags`, a post carries its key's `d` first when it's replaceable, then a `g` for each cell of its chain,
coarsest first, a `t` for each topic, the labels' `L` and an `l` for each label under it, and its `expiration` when it
has one. A read's filters together ask for what one filter would; each holds at most `maximumValuesPerFilter` values
across its kinds, authors and tags, and the first hold the cells the cover lists first. A read that asks for labels
asks for their namespace as `#L` too, `ugc` in every case, so the same label under another namespace isn't read. The
list may be longer than a relay's `max_filters`: send it over as many requests as that needs.

In `geohash`, neighbours run north, north-east, east, south-east, south, south-west, west, north-west, leaving out any
across a pole. A covering holds the cells whose nearest point is within the radius and a metre more, measured on a
sphere of 6,371,008.8 m: the centre's cell first, then each cell's neighbours in that order, breadth-first.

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
