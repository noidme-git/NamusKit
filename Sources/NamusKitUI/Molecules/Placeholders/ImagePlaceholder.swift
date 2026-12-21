import SwiftUI

/// What shows where an image isn't: one with nothing to show yet, one that failed to load, or one hidden until the
/// person may see it.
///
/// It fills the space it's given with the theme's card surface, in a rectangle, and a symbol in the middle in the
/// palette's icon colour: a photo for an empty image, a photo with an exclamation mark for a failed one, a lock for a
/// hidden one. The symbol grows with Dynamic Type up to the size of `.title2` type, and shrinks to fit a small
/// thumbnail. Give it the image's frame, and clip it to the image's shape as you clip the image, if that isn't square.
///
/// ```swift
/// ImagePlaceholder(.failed, accessibilityLabel: Text("Blue cotton shirt"))
///     .frame(width: 120, height: 160)
///     .clipShape(.rect(cornerRadius: theme.corners.medium))
/// ImagePlaceholder(.concealed)
///     .aspectRatio(3 / 4, contentMode: .fit)
/// ```
///
/// VoiceOver reads it as the image it stands for: by the image's label, if it has one, and with "Couldn't load" or
/// "Hidden" when it failed or is hidden. It never reads what a hidden image shows, which the placeholder doesn't know.
/// An empty placeholder without a label is decoration, and VoiceOver skips it. It writes nothing to the log: the view
/// that loads the image writes its loads and failures.
///
/// Don't use it for a whole view that's loading: mark that view with `skeleton(_:)`.
///
/// - Made of: the theme's card surface and an ``Icon`` of the reason's symbol, fitted to the space, in the palette's
///   colour for marks.
/// - Used by: ``QRCodeImage`` for a code it can't draw, ``LoadedImage`` for an image that's empty, failed or hidden,
///   ``ProfileTile``, ``ProfilePhotoGallery`` and so ``ProfileCard`` for a profile with no photos, and an app's images
///   while they load, fail or stay hidden.
public struct ImagePlaceholder: View {
    /// Why there's no image.
    public enum Reason: Sendable, Hashable, CaseIterable {
        /// There's no image yet, or none at all.
        case empty
        /// The image failed to load.
        case failed
        /// The image is hidden until the person may see it; the app keeps it off the device until then.
        case concealed

        /// The SF Symbol in the middle.
        var systemImage: String {
            switch self {
            case .empty: "photo"
            case .failed: "photo.badge.exclamationmark"
            case .concealed: ConcealedLook.symbol
            }
        }

        /// "Couldn't load": what VoiceOver adds to the label of an image that failed to load.
        static var failedWords: LocalizedStringResource {
            LocalizedStringResource(
                "Couldn't load",
                bundle: #bundle,
                comment: "VoiceOver's reading of an image that failed to load, after the image's label."
            )
        }

        /// What VoiceOver adds to the image's label: why it doesn't show; nil for an empty image, which only stands
        /// for one.
        var spokenState: ViewAccessibility.Words? {
            switch self {
            case .empty: nil
            case .failed: .kit(Self.failedWords)
            case .concealed: .kit(ConcealedLook.hidden)
            }
        }

        /// Whether VoiceOver skips the placeholder: an empty one without a label is decoration, while a failed or
        /// hidden one says so, label or not.
        func isDecorative(hasLabel: Bool) -> Bool {
            self == .empty && !hasLabel
        }

        /// What VoiceOver hears of a placeholder for an image labelled `label`: one element, read as the image it
        /// stands for, by its label, with why it doesn't show as its value; nothing for an empty one without a label.
        func accessibility(label: Text?) -> ViewAccessibility {
            ViewAccessibility(
                isHidden: isDecorative(hasLabel: label != nil),
                element: .ignoringParts,
                label: label.map { .words(.given($0)) } ?? .own,
                value: spokenState,
                traits: .isImage
            )
        }
    }

    private let reason: Reason
    private let accessibilityLabel: Text?

    /// Creates a placeholder.
    ///
    /// - Parameters:
    ///   - reason: Why there's no image.
    ///   - accessibilityLabel: The label of the image it stands for, such as the ``ImageReference``'s; nil for none.
    public init(_ reason: Reason = .empty, accessibilityLabel: Text? = nil) {
        self.reason = reason
        self.accessibilityLabel = accessibilityLabel
    }

    @Environment(\.resolvedTheme) private var theme
    @TextScale(relativeTo: .title2) private var textScale

    /// The placeholder.
    public var body: some View {
        let side = ImagePlaceholderMetrics.largestSymbolSide(textScale: textScale)
        Icon(systemImage: reason.systemImage, sizing: .fitted)
            .frame(maxWidth: side, maxHeight: side)
            .padding(theme.spacing.xSmall)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .surface(.card, in: Rectangle())
            .viewAccessibility(reason.accessibility(label: accessibilityLabel))
    }
}

/// The size of a placeholder's symbol.
enum ImagePlaceholderMetrics {
    /// The largest the symbol grows: the size of `.title2` type, scaled by Dynamic Type's `textScale` (1 at the
    /// default text size). In a smaller placeholder it shrinks, keeping the theme's extra-small spacing around it.
    static func largestSymbolSide(textScale: CGFloat) -> CGFloat {
        Typography.pointSize(of: .title2) * textScale
    }
}

#Preview("Image placeholder") {
    ThemesPreview {
        ForEach(ImagePlaceholder.Reason.allCases, id: \.self) { reason in
            ImagePlaceholder(reason)
                .frame(width: 72, height: 96)
        }
        ImagePlaceholder(.failed)
            .frame(width: 28, height: 28)
            .clipShape(.circle)
    }
}
