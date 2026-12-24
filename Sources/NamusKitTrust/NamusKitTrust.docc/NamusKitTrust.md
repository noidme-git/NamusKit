# ``NamusKitTrust``

How far to trust a person: verification marks that say what an issuer checked, the signals an app's sources know of
a person, and a policy that weighs them, with no backend and no screens of its own.

## Overview

People meet strangers in an app, such as a buyer and a seller, and a fake account can pose as the app's own support.
This kit tells a screen what the app knows of a person, so it can show the facts rather than guess:

- A ``VerificationMark`` says what an issuer checked about a person, such as their phone number, in the issuer's own
  words, and for how long the check holds. A mark never claims that someone is genuine or can be trusted: it says
  only what was checked.
- ``TrustSignals`` are what one of the app's sources knows of a person: when they were first seen, their marks, how
  far they are through contacts, and how many contacts they share with the person using the app. The answers of
  several sources are merged into one.
- A ``TrustPolicy`` weighs a person's signals into a ``TrustAssessment``: where they stand (the person using the app,
  one of the app's operators, someone they know, someone checked, or a stranger), the marks that count, and whether
  their account is new. Only the operators' own keys stand as an operator, and only marks from the issuers the app
  trusts, about the person and still valid, count.
- A ``TrustGraph`` of who knows whom gives how far one person is from another, by a search held to a few steps, and
  how many contacts two people share.

The app hands in what it knows through ``TrustSource``, a seam that names no backend: its contacts, for instance,
through a ``ClosureTrustSource``, so the kit imports no contacts kit. A ``TrustBook`` asks every source at once,
merges and weighs their answers, and keeps them for a while, and it's where a screen asks about the people it shows.

This kit is apart from NamusKitSafety, which is about a person's own safety: an SOS, check-ins and reminders.

### Words and privacy

The kit ships no strings. A mark's words are its issuer's, shown as they are, and a screen names each standing in
the app's own words. A mark, a person's signals and their identifiers are personal data: the values here don't log,
and code that logs writes an identifier only redacted, and never a mark's words.

## Topics

### Essentials

- <doc:GettingStarted>

### Marks

- ``VerificationMark``

### Signals and their sources

- ``TrustSignals``
- ``TrustSource``
- ``ClosureTrustSource``
- ``TrustError``

### Weighing them

- ``TrustPolicy``
- ``TrustAssessment``
- ``TrustGraph``

### Asking about people

- ``TrustBook``
