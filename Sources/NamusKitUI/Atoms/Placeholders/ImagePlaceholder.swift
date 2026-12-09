import SwiftUI

/// What shows where an image isn't: one with nothing to show yet, one that failed to load, or one hidden until the
/// person may see it.
///
/// It fills the space it's given with the theme's card surface and a symbol in the middle in the palette's icon
/// colour: a photo for an empty image, a photo with an exclamation mark for a failed one, a lock for a hidden one. Give
/// it the image's frame and shape, as the image would have.
///
/// ```swift
/// ImagePlaceholder(.failed, accessibilityLabel: Text("Blue cotton shirt"))
///     .frame(width: 120, height: 160)
/// ImagePlaceholder(.concealed)
///     .aspectRatio(3 / 4, contentMode: .fit)
/// ```
///
/// VoiceOver reads it as the image it stands for: by the image's label, if it has one, and with "Couldn't load" or
/// "Hidden" when it failed or is hidden. It never reads what a hidden image shows, which the placeholder doesn't know.
/// An empty placeholder without a label is decoration, and VoiceOver skips it. It writes nothing to the log: the view
/// that loads the image writes its loads and failures.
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
            case .concealed: "lock.fill"
            }
        }

        /// What VoiceOver adds to the image's label: why it doesn't show; nil for an empty image, which only stands
        /// for one.
        var spokenState: Text? {
            switch self {
            case .empty:
                nil
            case .failed:
                Text(
                    "Couldn't load",
                    bundle: #bundle,
                    comment: "VoiceOver's reading of an image that failed to load, after the image's label."
                )
            case .concealed:
                Text(
                    "Hidden",
                    bundle: #bundle,
                    comment: "VoiceOver's reading of an image hidden until the person may see it, after its label."
                )
            }
        }

        /// Whether VoiceOver skips the placeholder: an empty one without a label is decoration, while a failed or
        /// hidden one says so, label or not.
        func isDecorative(hasLabel: Bool) -> Bool {
            self == .empty && !hasLabel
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

    /// The placeholder.
    public var body: some View {
        Image(systemName: reason.systemImage)
            .font(theme.typography.font(.title2))
            .foregroundStyle(theme.palette.icon)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .surface(.card)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel ?? Text(verbatim: ""))
            .accessibilityValue(reason.spokenState ?? Text(verbatim: ""))
            .accessibilityAddTraits(.isImage)
            .accessibilityHidden(reason.isDecorative(hasLabel: accessibilityLabel != nil))
    }
}

#Preview("Image placeholder") {
    ThemesPreview {
        ForEach(ImagePlaceholder.Reason.allCases, id: \.self) { reason in
            ImagePlaceholder(reason)
                .frame(width: 72, height: 96)
        }
    }
}
