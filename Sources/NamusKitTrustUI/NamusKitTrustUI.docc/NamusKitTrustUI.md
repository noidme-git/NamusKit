# ``NamusKitTrustUI``

How far to trust a person, on screen: NamusKitTrust's assessments wired to the marks NamusKitUI draws after a name,
with no look and no words of its own.

## Overview

The kit wires two kits together and draws nothing new: NamusKitTrust's `TrustBook` weighs what the app knows of a
person into a `TrustAssessment`, and NamusKitUI's rows, titles and cards show what was checked about them and one
status after their name.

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
