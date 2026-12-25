# Getting started

Hand the kit what the app knows of people, name the people who run the service, ask a trust book about the people a
screen shows, and show the answers in the app's own words.

## Hand in what the app knows

Each thing the app knows of people is a ``TrustSource``. The app's contacts come in through a ``ClosureTrustSource``,
so this kit needs no contacts kit: the closure, the app's own code, says how far each person is from the one using
the app and how many contacts the two share, and leaves out the people it knows nothing of.

```swift
import NamusKitCore
import NamusKitTrust

let contacts = ClosureTrustSource { people in
    // The app's own lookup, over whatever keeps its contacts.
    await contactBook.trustSignals(for: people)
}
```

A source throws ``TrustError/unavailable`` when it can't answer, such as before the person allows access to their
contacts, and the book goes on without it.

## Name the operators

The operators are the people who run the service, such as its support. Their keys are the app's own, pinned in the
app as it ships, never read from a server or a profile, so no one can add themselves:

```swift
let policy = TrustPolicy(operators: pinnedOperatorKeys, trustedIssuers: pinnedIssuerKeys)
```

Only those keys stand as ``TrustAssessment/Standing/operator``, whatever marks anyone else holds. Marks count only
from `trustedIssuers`, and from the operators when it's empty. An account counts as new for 14 days after any source
first saw it, and while no source has: change `newAccountAge` and `knownDistance` to suit the app.

## Ask a trust book

A ``TrustBook`` asks every source at once, merges and weighs their answers, and keeps each source's for an hour. Make
one when the app starts, and add it to the app's data wipe:

```swift
let book = TrustBook(
    me: myPersonID,
    sources: [contacts],
    policy: policy,
    log: log // optional: notes counts and the sources that drop out under "trust.book", never a person or a mark
)

var registry = Registry()
book.register(into: &registry) // the app's data wipe forgets every answer the book keeps
```

A screen asks in batches, for the people on its rows, so the sources hear one question rather than one for each row:

```swift
let assessments = await book.assessments(of: Set(rows.map(\.person)))
```

The book waits for each source at most its time limit, 5 seconds by default, and answers with what the others know. It
keeps the others' answers, and the next question asks again only the source that dropped out, so contacts the person
hasn't allowed yet cost one question to that source alone. When the app learns something new of a person, such as when
they become a contact, it calls ``TrustBook/invalidate(_:)``, and the next question about them asks the sources.

## Show the answers

The kit ships no words and no views. An assessment holds where the person stands, the marks that count, and whether
their account is new; each mark's ``VerificationMark/checked`` words are its issuer's, shown as they are, and say what
was checked, never that someone is genuine.

The screens kit NamusKitTrustUI shows an assessment with the marks the design system already draws: the badges of
what was checked, each kind once and in one order, and the one status after a name, official for an operator and new
for a new account of anyone but the person using the app, in the app's own words. Its Getting Started sets an inbox's
people from a book's answers.

## Sources to come

Sources over Nostr come later with their own wiring kit, NamusKitTrustNostr: the badges trusted issuers award, turned
into marks, the people the person using the app follows, and the first-seen dates a configured provider publishes.
Until then, an app with such knowledge hands it in through a ``ClosureTrustSource``.
