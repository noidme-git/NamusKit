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

## Getting started

Ask the app's `TrustBook` about the people a screen shows, in one batch, and show each answer with the app's own
words for the two statuses and its own symbol for the marks the kit has no kind for:

```swift
import NamusKitChatsUI
import NamusKitTrust
import NamusKitTrustUI
import NamusKitUI

extension Highlight {
    /// How the app shows one of its operators, and a new account: its own words, symbols and tones.
    static let official = Highlight(Text("Official"), systemImage: "checkmark.shield.fill")
    static let newAccount = Highlight(Text("New account"), systemImage: "sparkles", tone: .warning)
}
```

An inbox's directory is a snapshot the app keeps current, so it holds the book's latest answers and sets each
person's verifications and highlight from them:

```swift
struct Directory: InboxDirectory {
    var contacts: [PersonID: String]
    var trust: [PersonID: TrustAssessment]

    func person(_ id: PersonID) -> InboxPerson {
        let assessment = trust[id]
        return InboxPerson(
            name: contacts[id] ?? String(localized: "Someone new"),
            verifications: assessment?.verificationKinds(systemImage: "checkmark.seal") ?? [],
            highlight: assessment?.highlight.map { Highlight($0, official: .official, newAccount: .newAccount) },
            isContact: contacts[id] != nil
        )
    }

    // group(_:) and subject(_:in:) as the app names its groups and subjects.
}

// As the rows change: one question to the book for everyone on them, then a new directory for the model.
let trust = await book.assessments(of: Set(people))
inbox.directory = Directory(contacts: contacts, trust: trust)
```

The same two values set a `ThreadSummary`'s `verifications` and `highlight`, for a conversation's title, and
`verificationKinds(systemImage:)` a `ProviderCard`'s `verifications`.

## Topics

### Statuses

- ``TrustHighlight``
