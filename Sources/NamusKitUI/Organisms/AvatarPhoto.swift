import NamusKitCore
import SwiftUI

extension Avatar {
    /// Shows the person's or group's photo, loaded through the app's ``ImageLoader``, over the initials once it
    /// arrives.
    ///
    /// The initials, or the symbol, show while the photo loads, and stay where there's no photo, no loader, or a load
    /// that fails: a face people know by its letters is never replaced by an empty or failed placeholder. The photo is
    /// asked for at the circle's size in pixels, so a list of faces loads small images, and loads again where the
    /// circle grows with Dynamic Type. A row the system reuses for another person drops the last person's photo at
    /// once, so it never shows the wrong face while the new one loads.
    ///
    /// ```swift
    /// Avatar(contact.name, colorSeed: contact.id)
    ///     .photo(contact.photo)
    ///     .presence(contact.presence)
    /// ```
    ///
    /// VoiceOver reads the avatar as before, by the person's name, as an image, whether or not the photo has loaded;
    /// never the photo's own label. Its loads go through the same one load as every ``LoadedImage``'s, and write the
    /// same entries under "ui.loaded-image": at debug each load it starts, with the reference redacted, and how long it
    /// took; at warning a load that failed, with the error's summary; at notice where no loader was given. Never the
    /// reference or the name.
    ///
    /// It returns a ``DecoratedAvatar``, so a ring, a presence dot and an edit button can be added to the same avatar.
    ///
    /// - Made of: an ``Avatar``, and the photo the app's loader gives through `\.imageLoader`.
    /// - Used by: an app's conversation rows, contact lists, people pickers and profiles.
    ///
    /// - Parameter reference: The photo to load; nil for none, which keeps the initials.
    public func photo(_ reference: ImageReference?) -> DecoratedAvatar {
        DecoratedAvatar(self).photo(reference)
    }
}

/// How an avatar loads its photo: what it asks the loader for, and the one load every loaded image goes through.
enum AvatarPhotoLook {
    /// What an avatar `diameter` points across, drawn at `displayScale`, asks the loader for: `reference`, at the
    /// circle's size in whole pixels. A new size, such as after the circle grows with Dynamic Type, is a new request.
    static func request(
        for reference: ImageReference?,
        diameter: CGFloat,
        displayScale: CGFloat
    ) -> LoadedImageRequest {
        LoadedImageRequest(
            referenceID: reference?.id,
            previewID: nil,
            attempt: 0,
            pixelSize: LoadedImageRequest.pixelSize(CGSize(width: diameter, height: diameter), scale: displayScale)
        )
    }

    /// Loads `reference` through `loader`, sized for `pixelSize`, as a ``LoadedImage`` loads its image, writing the
    /// same entries to `events`: the photo, kept with the reference it came from; nil without a photo, without a
    /// loader, or where the load failed or was cancelled, so the initials stay.
    static func load(
        _ reference: ImageReference?,
        loader: (any ImageLoader)?,
        pixelSize: CGSize,
        stopwatch: Stopwatch,
        events: LoadedImageEvents
    ) async -> KeptImage? {
        let phase = await LoadedImageLook.run(
            reference,
            loader: loader,
            pixelSize: pixelSize,
            stopwatch: stopwatch,
            events: events
        )
        guard let reference, case .loaded(let image) = phase else { return nil }
        return KeptImage(id: reference.id, image: image)
    }

    /// The photo an avatar shows for `reference`, with `shown` showing, once its load ends with `loaded`, or as the
    /// load starts, with nothing loaded yet: the photo loaded for it; else, where the load failed, was cancelled or
    /// had nothing to load, the one shown while it's this reference's, as a photo loaded at another size stays while
    /// a sharper one loads, and after that load fails; else none, so a row reused for another person drops the last
    /// one's face at once, and never shows a photo loaded for another reference.
    static func photo(
        _ loaded: KeptImage? = nil,
        for reference: ImageReference?,
        showing shown: KeptImage?
    ) -> KeptImage? {
        KeptImage.kept(loaded, for: reference) ?? KeptImage.kept(shown, for: reference)
    }
}
