# ``NamusKitMediaUI``

The brain of the screens that show photos and videos: a full-screen viewer, a gallery grid and a picker, connecting
NamusKitMedia to NamusKitUI's media values.

## Overview

NamusKitMediaUI draws nothing. It turns the app's media into ``MediaItem`` values and those into what NamusKitUI's
views take: an `ImageReference` for the app's image loader, a `ContentKind` with a clip's length, a `TransferState`
for a download, and an `ImagePlaceholder.Reason` for a picture that isn't showing. It groups a gallery by day, month
or year, decides which media downloads without being asked, pages a viewer through its items while carrying out
downloads, saving, sharing and removing, and keeps a picker's selection in order within the app's limits.

Editing, cameras, playing videos and keeping media out of screenshots stay in the app, which also moves the files:
the kit asks for that through the app's ``MediaService``.

## Getting started

Make an item for each photo or video the app shows, from the description NamusKitMedia made of it, the identifier the
app finds it by, and the date it's from. Say whether its file is on the device, and whether the person may take it out
of the app or see it. Here the media comes from NamusKitMessaging's messages; `descriptions`, `files` and
`keptInApp` stand for what the app keeps:

```swift
let items = messages.flatMap { message in
    message.body.attachments.compactMap { attachment -> MediaItem? in
        guard let descriptor = descriptions[attachment.reference] else { return nil }
        return MediaItem(
            id: attachment.reference,
            descriptor: descriptor,
            date: message.sentDate,
            isOnDevice: files.contains(attachment.reference),
            allowsExport: !keptInApp.contains(attachment.reference)
        )
    }
}
```

Show a gallery in sections with a ``GalleryGrouping``, and each picture through the app's image loader. NamusKitUI
shows the placeholder; the cell that loads an `ImageReference` with the app's `ImageLoader` is the app's own,
`PhotoCell` here:

```swift
ForEach(GalleryGrouping(by: .month).sections(of: items, now: .now)) { section in
    Section {
        ForEach(section.items) { item in
            if let picture = ImageReference(item) {
                PhotoCell(picture)
            } else {
                ImagePlaceholder(ImagePlaceholder.Reason(item, transferState: TransferState(item)))
            }
        }
    } header: {
        section.title
    }
}
```

Open a tapped item in a ``MediaViewerModel``, with the app's ``MediaService``, and tell it the cost of each path the
app's network monitor reports, so its ``DownloadPolicy`` can download what shows without being asked:

```swift
let viewer = MediaViewerModel(items: items, showing: tapped.id, service: media, log: log)
viewer.network = NetworkCost(path)
viewer.start()
```

Offer the viewer's buttons by ``MediaViewerModel/allows(_:)``, and send them to its actions. An item that doesn't
allow export shows but can't be saved or shared; a concealed one never downloads and offers nothing but removing it
from this device. The viewer removes from this device alone; to delete for everyone, the app deletes where the rules
for it live, such as its conversation's model, then passes the viewer the items left with
``MediaViewerModel/update(_:)``.

Keep a picker's selection in a ``MediaPickerModel``: the person's picks in order, numbered from 1, within
``SelectionLimits``, with a ``SelectionRefusal`` to tell them when one stays out.

The models write what they do to the app's NamusKitCore `Log`, under "media-ui.viewer" and "media-ui.picker", with
items only as redacted identifiers.

## Topics

### Items

- ``MediaItem``
- ``MediaService``

### Galleries

- ``GalleryGrouping``
- ``GallerySection``

### Viewing

- ``MediaViewerModel``
- ``MediaAction``
- ``MediaViewerFailure``
- ``ShareableFile``
- ``DownloadPolicy``
- ``NetworkCost``

### Picking

- ``MediaPickerModel``
- ``SelectionLimits``
- ``SelectionRefusal``
