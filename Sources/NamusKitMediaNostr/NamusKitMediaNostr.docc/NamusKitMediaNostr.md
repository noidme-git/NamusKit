# ``NamusKitMediaNostr``

NamusKitMedia's photo host seam on Blossom servers, through NamusKitNostr's Blossom client: public photos kept
under the SHA-256 of their bytes, each upload signed by the app's signer, copied to more servers when the app asks,
and taken down again.

## Overview

NamusKitMedia prepares photos and sends nothing: a `PhotoHost` is its seam for publishing one. A
``BlossomPhotoHost`` is that seam on Blossom servers, which keep each file under its SHA-256 and anyone with its
address can fetch.

```swift
let servers = [URL(string: "https://media.example.com/")!]
let host = BlossomPhotoHost(
    client: BlossomClient(servers: servers, log: log),
    servers: servers,
    signer: LocalSigner(key),
    log: log
)

let photo = try await PhotoProcessor(log: log).prepare(.file(pickedURL), settings: .standard)
let hosted = try await host.publish(photo)
// Later, to take it down:
try await host.remove(hosted)
```

### What goes up

The host takes only a photo `PhotoProcessor` prepared with `MetadataPolicy.removeAll`, and refuses any other
before a request, so nothing it publishes says where it was taken or with what. It publishes the photo and then its
thumbnail, each as a file of its own:

- Each file is sent even to a server that keeps it already. A server may keep one file for several keys and take it
  down only for the keys that sent it, so sending it makes the file the signer's to take down, and another key's
  photo of the same bytes stays. Trying again after a publish failed partway sends the photo again, at most its
  bytes once more.
- Before an upload, the server is asked whether it would take the file (BUD-06), so bytes it would refuse are never
  sent.
- Each upload carries a kind-24242 authorization the signer signs for that one file, on that one server, for a short
  while, and the server's answer must describe those bytes.
- With `copies` above 1, each next server is asked to copy the file from the first (BUD-04), so the device sends it
  once. Each fetches it from the first server at once, so that server must serve a new file as soon as it takes it:
  one that holds new files back, such as until a safety check passes, fails every publish that keeps copies.

A server never changes a file, so a photo is resized and stripped on the device first. Taking a photo down deletes
it and its thumbnail, by their hashes, from every one of the host's servers, those past its copies too, so a copy
kept while the host kept more goes as well.

### Servers and signers are the app's

The kit names no server. The servers a host publishes to, how many keep each file, and the signer are the app's,
and one `BlossomClient` serves them all: a marketplace's host signs with the seller's own key, through a
`NostrSigner`, so the photos are the seller's to take down; another part of the same app can move blobs in transit
through the same client, each signed with a key made for it alone. The client reaches only the servers it lists.

### Errors and the log

A server's answer becomes one of `MediaError`'s host cases: `rateLimited(retryAfter:)` with the wait it names,
`unauthorized`, `tooLarge`, `hostUnavailable` or `hostRefused`; ``BlossomPhotoHost`` lists which answer is which.
The host logs under "media-nostr" what it publishes and takes down and what fails: sizes, counts and errors, never a
file's hash, its address or a server.

## Topics

### Hosting photos

- ``BlossomPhotoHost``
