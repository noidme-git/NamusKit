# ``NamusKitTrustUI``

How far to trust a person, on screen: NamusKitTrust's assessments wired to the marks NamusKitUI draws after a name,
with no look and no words of its own.

## Overview

The kit wires two kits together and draws nothing new: NamusKitTrust's `TrustBook` weighs what the app knows of a
person into a `TrustAssessment`, and NamusKitUI's rows, titles and cards show what was checked about them and one
status after their name.

- `VerificationKind.init(_:systemImage:)` shows a `VerificationMark` as the badge of what was checked: a phone
  number, an email address, an identity, a photo or a purchase as the kit's own kind, and a business or a kind its
  issuer names itself as the app's own, in the issuer's words as they are, with the app's symbol. A mark never shows
  as a seller: it says what was checked, never more.
- `TrustAssessment.verificationKinds(systemImage:)` gives the badges after a person's name: each kind of their marks
  once, in one order whatever order the marks come in, for an inbox person's verifications or a provider card's.
- `TrustAssessment.highlight` gives the one status a name shows, a ``TrustHighlight``: official for one of the app's
  operators, so people tell the service's own support from a stranger posing as it, and a new account for anyone
  else but the person using the app whose account is new.
- `Highlight.init(_:official:newAccount:)` makes NamusKitUI's highlight for a status, in the app's own words, symbol
  and tone for each.

### Words and privacy

The kit ships no strings: the app words each status, so a name never shows a word the app didn't choose. The kit's
code is pure value code and writes nothing to the log.

## Topics

### Statuses

- ``TrustHighlight``
