# Verifying accessibility

What the renderer applies for VoiceOver, what its tests check, and the check on a device that confirms the rest.

## What the renderer applies

A node's `a11y` says what VoiceOver reads beyond what its component gives. Each part applies only when the node gives
it: a label, hint or value; `hidden`; `header`; a `sortPriority`; named `actions`. A node that gives none of them
leaves its component's own accessibility as the component set it, so the parts a NamusKitUI component hides as
decorative stay hidden, and the order it gives its parts stays.

## What hasn't been checked yet

The kit's tests check which modifiers a node's view applies, and that each is turned off when the node says nothing.
They can't check what VoiceOver then reads: SwiftUI on the Mac builds no accessibility tree for a view drawn off
screen, and NamusKitUI keeps the accessibility its components apply to itself. So two things wait for a device:

- **Hidden decorations survive.** A component's own hidden parts, such as a `RatingSymbol`, stay hidden under a node
  that doesn't set `hidden`.
- **A component's own order survives.** A component that orders its parts, such as a `ListRow`, which reads its title
  before its leading content, keeps that order under a node that doesn't set `sortPriority`.

Until both are checked on a device, don't promise either in an app's accessibility notes.

## The check

Run it on an iPhone with VoiceOver on, in an app that draws a project holding these two screens' nodes, none of which
gives `hidden`, `sortPriority` or `actions`:

```json
{ "type": "HStack", "children": [
  { "type": "RatingSymbol", "props": { "fill": 1 } },
  { "type": "Text", "props": { "text": { "verbatim": "4.5" } } }
] }
```

```json
{ "type": "ListRow", "props": { "title": { "verbatim": "Asha" } },
  "slots": { "leading": { "type": "Avatar", "props": { "name": { "verbatim": "Asha" } } } } }
```

1. Swipe through the first. VoiceOver reads "4.5", and never lands on the star.
2. Swipe to the second. VoiceOver reads the row as one element, with its title, "Asha", before anything the avatar
   says.
3. Give the star's node `"a11y": { "hidden": false }`, and swipe through the first again. VoiceOver still never lands
   on the star: `false` is what a node that says nothing means, so the star keeps its own hidden flag.

The renderer passes when steps 1 to 3 read as written. If VoiceOver lands on the star, or reads the avatar before the
title, a node that gives nothing is still overriding its component, and the part of the renderer's accessibility
modifier that applies it must apply only when the node gives one. Note the result, the device and the system version
in the pull request that ships the check.
