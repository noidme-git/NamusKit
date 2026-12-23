# Getting started

Give an app an identity, share its public half, and sign, seal and open messages.

## Load the app's identity

Keep identities in a ``KeyRing`` over the app's secret store, such as a keychain service of their own. Load the
identity at launch, and make it on the first launch:

```swift
import NamusKitCore
import NamusKitIdentity

let keychain = KeychainSecretStore(service: "com.example.app.identities")
let identities = KeyRing<Identity>(secrets: keychain, namespace: "identities")
let identity = try await identities.loadOrCreate(named: "main")
```

If the secret store can't be read yet, for example a keychain before the device's first unlock, the call throws the
secret store's error and makes nothing, so the app can try again once it's readable. Every key the ring writes is
read back, so a key the secret store didn't keep fails with ``IdentityError/notSaved`` instead of being handed out.

A ring keeps one key type. Keep a key of another purpose, such as a ``SigningKey``, in a ring with a namespace of its
own, `KeyRing<SigningKey>(secrets: keychain, namespace: "install-keys")`; a type of the app's own joins in by
conforming to ``StoredKey``.

Give the ring the app's log, `KeyRing<Identity>(secrets: keychain, namespace: "identities", log: log)`, and it writes
what it loads, makes, saves, rotates and removes, and what fails, under "identity.key-ring". Names and namespaces are
written redacted, and keys never. Keys, signing and sealing are values, and don't log: the code that calls them logs
what it does.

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

Start what you sign with a label for its purpose, so a signature made for one purpose can't serve another:

```swift
let statement = Data("invite:2026-12-08".utf8)
let signature = try identity.signingKey.signature(for: statement)
let isAuthentic = contact.verifyingKey.isValidSignature(signature, for: statement)
```

## Seal a message to a contact

``Identity/seal(_:to:authenticating:)`` signs a message for one recipient and seals it to them: only they can open it,
and opening tells them who sealed it. Associated data, such as a header sent alongside, binds the message to its
context without being sealed with it:

```swift
let header = Data("message-42".utf8)
let sealed = try identity.seal(message, to: contact, authenticating: header)

// On the contact's device:
let (opened, sender) = try theirIdentity.open(sealed, authenticating: header)
guard sender.fingerprint == expectedFingerprint else { return }
```

The signature names both identities, so a recipient can't pass the message on as if it had been sealed to someone
else, and only the recipient learns who sealed it. The recipient can show others that you sealed it to them; when you
must be able to deny it, seal with shared keys instead. A copy can arrive twice, so check an identifier inside the
message before acting on it twice.

When the sender must stay unknown even to the recipient, seal to the contact's agreement key alone:
`contact.agreementKey.seal(message)`, which they open with `theirIdentity.agreementKey.open(sealed)`.

## Share keys with a contact

Two identities agree the same pair of ``SecretKey`` values, one for each direction, from their own private key and the
other's public identity. The keys name both identities, so a message sealed one way never opens the other way:

```swift
let keys = try identity.sharedKeys(with: contact, info: Data("chat".utf8))
let box = try keys.sending.seal(message)

// On the contact's device, with the keys it agreed with this identity:
let opened = try theirKeys.receiving.open(box)
```

The keys stay the same for as long as both identities do, so they have no forward secrecy: whoever later learns either
private agreement key can open everything sealed with them. Derive keys for narrower purposes with
``SecretKey/derivedKey(info:salt:)``.

## Rotate and remove

``KeyRing/rotate(named:keepingPreviousAs:)`` replaces an identity with a new one and keeps the previous one under
a second name, stored before the replacement so no failure loses it. Sign the new public identity with the previous
signing key so contacts can trust the change, keep the previous identity while messages sealed to it may still arrive,
then remove it:

```swift
let rotation = try await identities.rotate(named: "main", keepingPreviousAs: "main-previous")
// Later, once nothing sealed to the previous identity is still on its way:
try await identities.remove(named: "main-previous")
```

``KeyRing/removeAll()`` removes every key in the ring. ``KeyRing/wipeStep()`` makes its step for the app's data wipe,
in the wipe's last phase, so the steps that still need the keys run first:

```swift
var registry = Registry()
registry.add(identities.wipeStep()) // the app's data wipe removes every identity
```
