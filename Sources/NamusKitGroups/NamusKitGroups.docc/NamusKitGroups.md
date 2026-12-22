# ``NamusKitGroups``

Groups with members and admins, kept in agreement on every member's device without a server, and a key per epoch that
seals the group's messages.

## Overview

A group has a name, members, and admins who change who's in it. Every change is a record its author signs, and every
member's ``GroupStore`` applies the records in one order it computes the same way as everyone else's, so all of them
agree on the group whatever order the records arrived in, and through whichever transport.

- **Changes.** A ``Change`` creates the group, adds, removes, promotes or demotes a member, renames the group, records a
  member leaving, or rotates the key; you make one with a ``Change/Edit``. ``GroupState/allows(_:by:)`` says whether the
  group's rules allow one, so an app shows only the actions that will work. Admins rank by when they became admins: an
  admin removes or demotes only those who became admins after them, so two admins can never remove each other, and
  while the creator stays an admin, nobody can remove them.
- **Agreement.** Each record names the records its author had seen, so a group's history tells changes made one after
  another from changes made at the same time. Changes made at the same time apply by date, then author, then
  identifier, the same on every device. Taking someone out also cancels their records made at the same time as their
  removal, whatever date they claim, so nobody undoes a removal by dating a record back.
- **Epochs.** Whenever who's in the group changes, the store that made the change rotates the group's key: a new random
  key for the next epoch, sealed to each member. Someone taken out can't read what's sent after, nor send for longer
  than a short grace period, and someone added can't read what was sent before. A message names its epoch and the key
  that sealed it, and each store keeps the keys of a few recent epochs for messages that arrive late.
- **Messages.** ``GroupStore/seal(_:in:)`` seals content with the current epoch's key and signs it as yours;
  ``GroupStore/open(_:)`` checks the signature and that the sender held the epoch's key, and returns a
  ``GroupMessage``.
- **Deliveries.** The store never sends anything. Changes come back as ``Delivery`` values, each signed by you and
  sealed to one member, for the app to deliver over any transport; what arrives goes to ``GroupStore/receive(_:)``,
  which takes deliveries only from members, and holds a group someone added you to as a
  ``GroupStore/Invitation`` until you accept it.

A group's history lives in an app's file store and its keys in its secret store, both passed in, so tests run on
in-memory stores.

## Topics

### Essentials

- <doc:GettingStarted>
- <doc:DataFormats>

### Groups

- ``GroupStore``
- ``GroupState``
- ``GroupID``
- ``Member``
- ``Role``

### Changes

- ``Change``
- ``Delivery``
- ``GroupStore/Invitation``

### Messages

- ``GroupMessage``

### Errors

- ``GroupsError``
