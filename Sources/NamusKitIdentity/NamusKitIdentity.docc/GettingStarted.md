# Getting started

Give an app an identity, share its public half, and sign, seal and open messages.

## Load the app's identity

Keep identities in an ``IdentityStore`` over the app's secret store. Load the identity at launch, and make it on the
first launch:

```swift
import NamusKitIdentity

let identities = IdentityStore(secrets: keychain)
let identity = try await identities.loadOrCreate(named: "main")
```

If the secret store can't be read yet, for example a keychain before the device's first unlock, the call throws the
secret store's error and makes nothing, so the app can try again once it's readable.

## Share the public half

A ``PublicIdentity`` is safe to share. Put it in JSON with `Codable`, or in a link or QR code as text:

```swift
let text = identity.publicIdentity.base64URLEncodedString()
let contact = try PublicIdentity(base64URLEncoded: text)
```

To check that a contact is who they say, compare fingerprints in person: show `contact.fingerprint.formatted()`, all
64 digits, on both devices. The ``Fingerprint/FormatStyle`` `.short` shows the first 16, for lists and titles; in
SwiftUI, `Text(contact.fingerprint, format: .short)`.

## Sign and verify

```swift
let message = Data("invite:2026-12-08".utf8)
let signature = try identity.signingKey.signature(for: message)
let isAuthentic = contact.verifyingKey.isValidSignature(signature, for: message)
```

## Seal to a contact and open

Sealing needs only the contact's public agreement key; only their private key opens it. Associated data, such as a
header sent alongside, binds the message to its context without being sealed with it:

```swift
let header = Data("message-42".utf8)
let sealed = try contact.agreementKey.seal(message, authenticating: header)

// On the contact's device:
let opened = try theirIdentity.agreementKey.open(sealed, authenticating: header)
```

The sealed message doesn't say who sealed it. To prove that, sign the message and seal the signature with it.

## Share a key and seal with it

Two identities agree the same ``SecretKey`` from their own private key and the other's public key. Derive one key per
purpose from it:

```swift
let shared = try identity.agreementKey.sharedKey(with: contact.agreementKey, info: Data("chat".utf8))
let messageKey = shared.derivedKey(info: Data("messages".utf8))
let box = try messageKey.seal(message)
```

## Rotate and remove

``IdentityStore/rotate(named:keepingPreviousAs:)`` replaces an identity with a new one and keeps the previous one under
a second name, stored before the replacement so no failure loses it. Sign the new public identity with the previous
signing key so contacts can trust the change, keep the previous identity while messages sealed to it may still arrive,
then remove it:

```swift
let rotation = try await identities.rotate(named: "main", keepingPreviousAs: "main-previous")
// Later, once nothing sealed to the previous identity is still on its way:
try await identities.remove(named: "main-previous")
```

``IdentityStore/removeAll()`` removes every identity in the store; it's the step to run in an app's data wipe.
