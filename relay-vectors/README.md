# Relay vectors

What the kits make for the inputs a relay also handles, so a relay's own tests can check that it does the same. The
kits' tests write these files and check them on every run; a relay's tests only read them. The data is neutral:
everyday or made-up words, never a person's name, an app's text, a key anyone uses or an address. Where an area
needs keys, they're made for its cases alone, from its own words, and nothing else holds them.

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
Bytes are written in lowercase hex.

| Area | Made by | `input` | `expect` |
|---|---|---|---|
| `fold` | NamusKitCore's fold, with no locale (`FoldVectorTests`) | `text` | `folded`: the text folded |
| `push-envelope` | NamusKitNotifications' push relay format (`PushEnvelopeVectorTests`) | `serverKeyID`, `serverPrivateKey`, `requestLabel`, `answerLabel`, `ephemeralPrivateKey`, `requestID`, `request` (JSON text), `answer` (JSON text), `answerNonce` | `envelope`: the request sealed; `answerKey`: its context's export; `sealedAnswer`: the answer sealed under that key and the nonce, the request ID its associated data |
| `push-passes` | NamusKitNotifications' push passes and the requests that set an install's lines (`PushPassVectorTests`) | `kind` `pass`: `serverKeyID`, `serverPrivateKey`, `passLabel`, `ephemeralPrivateKey`, `classes`, `madeAt`, `softEnd`, `audience`, `installKey`, `voipToken`, `alertToken`; `kind` `set`: `installPrivateKey`, `installKey`, `linesLabel`, `requestID`, `time`, `lineLife`, `notBefore` (left out for none), `entries` (each `audience` and `deny`) | a pass: `sealed`, the pass; `plaintext`, what's inside it; `entryKey`, its audience's line key. A set: `request`, as a relay gets it without its `sig`, which CryptoKit makes afresh each time; `message`, what the signature covers, for the relay to sign with the install key and check |
| `tokens` | NamusKitSearch's tokenizer (`TokenVectorTests`) | `text` | `tokens`: the words and emoji in `text`, in order, each with its `key`, the token folded as `fold` folds, without the spaces, controls and ASCII other than a-z and 0-9 that a compatibility form can bring (`⑴` folds to `(1)`, and its key is `1`), and where it is: `start` and `end`, offsets in UTF-8 bytes, the end left out |

Offsets in UTF-8 bytes slice the text as a relay holds it, as bytes, with no conversion: in `"Fenré 🌧"`, `🌧` is
`{"end":11,"key":"🌧","start":7}`.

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
