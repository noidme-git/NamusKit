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
| `attest-client-data` | NamusKitNostr's `RelayCredential.attested`, over a fake App Attest device (`AttestationVectorTests`) | One login: `label`, `tagName`, `relay` (its URL as the login's `relay` tag holds it), `challenge`, `loginKey` (the login's public key in hex), `keyID` (as App Attest gave it, in standard base64), `assertion` (what App Attest made, in hex), and while the relay doesn't know the key `attestation` (in hex) | `assertionClientData`: its fields one a line, `label`, `assertion`, `relay`, `challenge` and `loginKey`, with no line break at the end; `assertionClientDataHash`: its SHA-256 in hex, which App Attest signs over; while there's an attestation, `attestationClientData`, its fields `label`, `attestation`, `relay` and the key ID as the tags spell it, and `attestationClientDataHash`; `tags`: the login's proof tags, `[tagName, "assertion", keyID, assertion]`, then while there's an attestation `[tagName, "attestation", keyID, attestation]`, the key ID and objects in unpadded base64url (App Attest's 32-byte key ID is 43 characters). The objects are made-up bytes: a relay checks a real one with Apple's certificates and the key it keeps |
| `blossom-auth` | NamusKitNostr's `BlossomClient`, signing with a test key (`BlossomAuthVectorTests`) | `action` (`upload` or `delete`), `author` (a public key in hex), `createdAt` and `lifetimeSeconds` (whole seconds), `server` (a URL), `sha256` (the blob's) | `authorization`: the `Authorization` header's value, `Nostr ` and the event's JSON in base64; `event`: that event, kind 24242 with its `t`, `x`, `expiration` and `server` tags. Check its `id` and `sig`; a signature is never made again to compare |
| `fold` | NamusKitCore's fold, with no locale (`FoldVectorTests`) | `text` | `folded`: the text folded |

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
