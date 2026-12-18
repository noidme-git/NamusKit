import SwiftUI

/// Where a loaded image's load is, without the image: what the image tells the kit's control it's drawn in, through
/// ``LoadedImageStageKey``.
enum LoadedImageStage: Hashable, Sendable {
    /// It's loading, or about to.
    case loading
    /// It's loaded.
    case loaded
    /// It failed to load.
    case failed
    /// It may not be seen yet.
    case concealed
    /// There's no loader to load it with.
    case empty

    /// The stage `phase` is at.
    init(_ phase: LoadedImagePhase) {
        switch phase {
        case .loading: self = .loading
        case .loaded: self = .loaded
        case .failed: self = .failed
        case .concealed: self = .concealed
        case .empty: self = .empty
        }
    }

    /// What shows of an image whose load is at this stage: a lock for an image that may not be seen, with or without
    /// a loader; else an empty placeholder where there's no loader to load it with; else this stage.
    func shown(hasReference: Bool, hasLoader: Bool) -> LoadedImageStage {
        guard hasReference else { return .concealed }
        guard hasLoader else { return .empty }
        return self
    }
}

/// How a loaded image tells the kit's control it's drawn in, such as a thumbnail's button, where its load is: the
/// first image's stage, for a control that draws more than one.
struct LoadedImageStageKey: PreferenceKey {
    static let defaultValue: LoadedImageStage? = nil

    static func reduce(value: inout LoadedImageStage?, nextValue: () -> LoadedImageStage?) {
        value = value ?? nextValue()
    }
}

/// What the kit's control a loaded image is drawn in reads of the image, in its own element, which leaves its parts
/// out: the image's label and why it doesn't show yet, as the image on its own reads them, and "Try Again" among the
/// control's actions once its load failed. So VoiceOver hears the picture in a thumbnail, a quote or a link's card,
/// and the control keeps every tap.
struct LoadedImageReading: Equatable {
    /// What the image shows.
    let stage: LoadedImageStage
    /// The image's label, from its reference; nil for a decorative image, and for one that may not be seen yet.
    let label: Text?

    /// The reading of the image `reference` names, whose load the image reported at `stage`, with or without a loader
    /// to load it with.
    init(_ stage: LoadedImageStage, of reference: ImageReference?, hasLoader: Bool) {
        self.stage = stage.shown(hasReference: reference != nil, hasLoader: hasLoader)
        label = reference?.accessibilityLabel
    }

    /// What the control reads of the image after its own words: its label, then why it doesn't show yet, "Loading"
    /// or "Couldn't load"; for an image that may not be seen yet, "Hidden" alone.
    var words: [Text] {
        switch stage {
        case .loaded, .empty: [label].compactMap { $0 }
        case .loading: [label, Text(SkeletonAccessibility.loadingWords)].compactMap { $0 }
        case .failed: [label, Text(ImagePlaceholder.Reason.failedWords)].compactMap { $0 }
        case .concealed: [Text(ConcealedLook.hidden)]
        }
    }

    /// The control's named actions for the image: "Try Again", which runs `retry`, the control's own action that loads
    /// it again, once its load failed; none otherwise.
    func actions(retry: some Hashable & Sendable) -> [ViewAccessibility.NamedAction] {
        stage == .failed ? [ViewAccessibility.NamedAction(.kit(KitWords.tryAgain), runs: retry)] : []
    }
}

extension View {
    /// Keeps `stage` at the stage the loaded image drawn in this view reports: for the kit's control that reads the
    /// image in its own element.
    func hearsLoadedImage(_ stage: Binding<LoadedImageStage>) -> some View {
        onPreferenceChange(LoadedImageStageKey.self) { heard in
            stage.wrappedValue = heard ?? .loading
        }
    }
}
