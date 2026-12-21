import SwiftUI

extension ActionTile {
    /// Creates an action tile with the app's picture in its symbol's shape, such as a payment service's logo: the
    /// picture loads through the app's ``ImageLoader``, and the symbol shows until it has loaded and wherever it fails.
    ///
    /// ```swift
    /// ActionTile("Pay", image: service.logo, systemImage: "creditcard") { pay(with: service) }
    /// ```
    ///
    /// - Parameters:
    ///   - titleKey: Its word, looked up in the app's strings.
    ///   - image: The picture shown in the symbol's place once it has loaded; nil shows the symbol alone.
    ///   - systemImage: The SF Symbol shown until the picture loads, and wherever it fails.
    ///   - style: The shape the picture and symbol take: a circle by default.
    ///   - badgeCount: A count shown on the picture, such as unread items; 0, the default, shows none.
    ///   - action: What a tap does.
    public init(
        _ titleKey: LocalizedStringKey,
        image: ImageReference?,
        systemImage: String,
        style: Style = .circle,
        badgeCount: Int = 0,
        action: @escaping () -> Void
    ) {
        self.init(
            Text(titleKey),
            image: image,
            systemImage: systemImage,
            style: style,
            badgeCount: badgeCount,
            action: action
        )
    }

    /// Creates an action tile with the app's picture, named by a localized string resource, such as one from a
    /// package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        image: ImageReference?,
        systemImage: String,
        style: Style = .circle,
        badgeCount: Int = 0,
        action: @escaping () -> Void
    ) {
        self.init(
            Text(titleResource),
            image: image,
            systemImage: systemImage,
            style: style,
            badgeCount: badgeCount,
            action: action
        )
    }

    /// Creates an action tile with the app's picture, named by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        image: ImageReference?,
        systemImage: String,
        style: Style = .circle,
        badgeCount: Int = 0,
        action: @escaping () -> Void
    ) {
        self.init(
            Text(title),
            image: image,
            systemImage: systemImage,
            style: style,
            badgeCount: badgeCount,
            action: action
        )
    }

    /// Creates an action tile with the app's picture, named by a `Text`, such as a formatted one.
    ///
    /// - Parameters:
    ///   - title: Its word.
    ///   - image: The picture shown in the symbol's place once it has loaded; nil shows the symbol alone.
    ///   - systemImage: The SF Symbol shown until the picture loads, and wherever it fails.
    ///   - style: The shape the picture and symbol take: a circle by default.
    ///   - badgeCount: A count shown on the picture; 0, the default, shows none.
    ///   - action: What a tap does.
    public init(
        _ title: Text,
        image: ImageReference?,
        systemImage: String,
        style: Style = .circle,
        badgeCount: Int = 0,
        action: @escaping () -> Void
    ) {
        self.init(title, systemImage: systemImage, style: style, badgeCount: badgeCount, action: action)
        self.image = image
    }
}

/// The app's picture on a tile, in the symbol's shape, once it has loaded; nothing before that or after a failure,
/// while the tile's symbol stands in, so it never shows a placeholder, a pulse no one sees, or a button of its own,
/// which would take the tile's taps. It tells the tile where its load is (`LoadedImageStageKey`). VoiceOver skips it:
/// the tile's word says what it does.
struct ActionTileImage: View {
    private let image: ImageReference
    private let style: ActionTile.Style

    @Environment(\.resolvedTheme) private var theme

    /// The picture `image` names, in the shape of a tile in `style`.
    init(_ image: ImageReference, style: ActionTile.Style) {
        self.image = image
        self.style = style
    }

    var body: some View {
        LoadedImage(image, failure: .blank, clip: .frame)
            .aspectRatio(1, contentMode: .fit)
            .clipShape(ActionTileLook.shape(style, in: theme))
            .viewAccessibility(.hidden)
    }
}

extension ActionTileLook {
    /// Whether a tile shows its picture in place of its symbol, whose load is at `stage`: once it has loaded, and
    /// never before or after a failure, while the symbol shows.
    static func showsImage(_ stage: LoadedImageStage) -> Bool {
        stage == .loaded
    }
}
