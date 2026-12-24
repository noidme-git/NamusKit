# ``NamusKitContacts``

Contacts, requests to become contacts, invites by link or QR code, and safety numbers to check each other's keys.

## Overview

A contact is someone's public identity with what they share about themselves and what you know of them. People become
contacts by request: one asks, the other accepts, or each asks the other. Invites start the asking: a signed link or QR
code with someone's keys and profile, which whoever opens it can send a request with.

- **Contacts.** A ``Contact`` is keyed by the fingerprint of its public identity, so one person is one contact whatever
  carried their messages. It has their ``Profile``, your nickname for them, and whether you've verified their keys.
  `PersonID(_:)` names them by that fingerprint for the kits that keep things by person, such as mutes, and
  `Fingerprint(_:)` reads it back.
- **Requests.** A ``ContactStore`` keeps contacts and pending ``ContactRequest``s in a file, and makes and reads the
  messages requests travel in; whom the person blocks it asks of the app's block list. It never sends anything itself: it hands the app a
  ``ContactMessage`` to deliver over any transport, and tells it what each message that arrives changed. Messages are
  signed by their sender for one recipient and sealed to that recipient.
- **Invites.** An ``Invite`` carries your public identity and profile, signed, until an expiration date. An
  ``InviteLinkFormat`` puts it in a link with the app's scheme and host, and reads links back, checking the signature
  and the date; a ``QRCode`` draws the link for someone to scan.
- **Safety numbers.** A ``SafetyNumber`` is 60 digits made from two identities, the same on both devices, for two people
  to compare and know nobody sits in the middle.

Names come from other people, so the kit cleans every name before an app can show it: no characters that hide or
reorder the text around them, no stacks of combining marks, no endless names. ``PersonName`` is the one rule for what
to call someone: a contact by their contact's name, anyone else by the start of their fingerprint, with the name they
gave themselves kept apart as their claim.

## Topics

### Essentials

- <doc:GettingStarted>
- <doc:DataFormats>

### Contacts

- ``Contact``
- ``Profile``
- ``PersonName``
- ``ContactStore``

### Requests

- ``ContactRequest``
- ``ContactMessage``

### Invites

- ``Invite``
- ``InviteLinkFormat``
- ``QRCode``

### Verifying

- ``SafetyNumber``

### Errors

- ``ContactsError``
