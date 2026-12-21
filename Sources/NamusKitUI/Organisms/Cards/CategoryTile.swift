import NamusKitCore
import SwiftUI

/// A category to open, such as "Shoes" or "Home and kitchen", as a picture over its name on a card: in a grid of a
/// shop's departments, or a row of them over results.
///
/// The tile is one button: the app's picture, filling its shape, then its title under it, centred, wrapping onto as
/// many lines as it needs. A tap runs the app's action. Where the tile is the category shown, as in a row over
/// results, it takes the theme's selected look, as a selected chip does, and VoiceOver hears it as selected. While its
/// picture loads, or where it fails, the theme's placeholder shows, and the tile keeps every tap. The app's `badge`,
/// such as "New", sits in a ``Badge`` over the picture's leading corner. A category that can't be shopped now, such as
/// one out of season, is `isAvailable: false`: its picture and title are dimmed and "Unavailable" is written under
/// them, so the state shows by words too; it stays a button people reach and tap, and the app decides what a tap on it
/// does.
///
/// ```swift
/// CategoryTile("Shoes", image: shoes.image) { open(shoes) }
/// CategoryTile(Text(category.name), image: category.image, isSelected: category.id == shown) { show(category) }
/// CategoryTile(Text(fresh.name), image: fresh.image, badge: Text("New"), isAvailable: fresh.isOpen) { open(fresh) }
/// ```
///
/// - States: normal; selected; badged; unavailable; picture loading or failed.
/// - Interactions: a tap opens the category, available or not.
///
/// VoiceOver reads it as one button by its title, then the badge's words and "Unavailable", where it has them, as its
/// value, selected while it's the category shown; the picture says nothing the title doesn't, so it's hidden, as are
/// the badge and the word under the title, which it reads in the value. The title wraps at every text size and the
/// tile mirrors in right-to-left languages, its badge with it. Its padding, the space under its picture, the badge's
/// inset and the picture's shape come from ``CategoryTileTokens``; the card's look from the theme's card surface and
/// corners, and the dimming from the theme's disabled opacity.
///
/// It writes to the log under "ui.category-tile", at info: a person opening it, with whether it was available. Never
/// its title, its badge or its picture.
///
/// Don't use it for a product: that's a ``ProductCard``. Don't use it for a filter that narrows results: that's a
/// chip.
///
/// - Made of: a button in the ``CardSurfaceButtonStyle`` holding a ``LoadedImage`` in the card's shape with a ``Badge``
///   over its corner, and the title and "Unavailable" in text roles.
/// - Used by: an app's departments, home screens and rows of categories over results.
public struct CategoryTile: View {
    private let title: Text
    private let image: ImageReference?
    private let badge: Text?
    private let isSelected: Bool
    private let isAvailable: Bool
    private let action: () -> Void

    /// Creates a category tile titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: The category's name, such as "Shoes".
    ///   - image: Its picture; nil shows the theme's placeholder.
    ///   - badge: A word or two over the picture's corner, such as "New"; none by default.
    ///   - isSelected: Whether it's the category shown; false by default.
    ///   - isAvailable: Whether it can be shopped now: unavailable, it's dimmed with "Unavailable" under its title, and
    ///     still takes taps; available by default.
    ///   - action: What a tap does, such as opening the category.
    public init(
        _ titleKey: LocalizedStringKey,
        image: ImageReference?,
        badge: Text? = nil,
        isSelected: Bool = false,
        isAvailable: Bool = true,
        action: @escaping () -> Void
    ) {
        self.init(
            Text(titleKey),
            image: image,
            badge: badge,
            isSelected: isSelected,
            isAvailable: isAvailable,
            action: action
        )
    }

    /// Creates a category tile titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        image: ImageReference?,
        badge: Text? = nil,
        isSelected: Bool = false,
        isAvailable: Bool = true,
        action: @escaping () -> Void
    ) {
        self.init(
            Text(titleResource),
            image: image,
            badge: badge,
            isSelected: isSelected,
            isAvailable: isAvailable,
            action: action
        )
    }

    /// Creates a category tile titled by a string shown as it is, such as a category's name from the app's data.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        image: ImageReference?,
        badge: Text? = nil,
        isSelected: Bool = false,
        isAvailable: Bool = true,
        action: @escaping () -> Void
    ) {
        self.init(
            Text(title),
            image: image,
            badge: badge,
            isSelected: isSelected,
            isAvailable: isAvailable,
            action: action
        )
    }

    /// Creates a category tile titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        image: ImageReference?,
        badge: Text? = nil,
        isSelected: Bool = false,
        isAvailable: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.image = image
        self.badge = badge
        self.isSelected = isSelected
        self.isAvailable = isAvailable
        self.action = action
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The tile.
    public var body: some View {
        let metrics = CategoryTileMetrics(theme.components.categoryTile, in: theme)
        Button {
            CategoryTileLook.open(isAvailable: isAvailable, events: CategoryTileEvents(log: log), action: action)
        } label: {
            VStack(spacing: metrics.spacing) {
                Group {
                    Color.clear
                        .aspectRatio(metrics.aspectRatio, contentMode: .fit)
                        .overlay {
                            LoadedImage(image, failure: .placeholder)
                        }
                        .clipShape(theme.corners.shape(for: .card))
                        .viewAccessibility(.hidden)
                        .overlay(alignment: .topLeading) {
                            if let badge {
                                // Read in the tile's value, after its title.
                                Badge(badge)
                                    .padding(metrics.padding)
                                    .viewAccessibility(.hidden)
                            }
                        }
                    title
                        .textRole(.label)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .opacity(isAvailable ? 1 : theme.opacities.disabled)
                if !isAvailable {
                    // Written at full strength, so it reads; VoiceOver hears it in the tile's value.
                    Text(KitWords.unavailable)
                        .textRole(.caption)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .viewAccessibility(.hidden)
                }
            }
            .padding(metrics.padding)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.cardSurface(isSelected: isSelected))
        .viewAccessibility(
            CategoryTileLook.accessibility(isSelected: isSelected, badge: badge, isAvailable: isAvailable)
        )
    }
}

#Preview {
    ThemesPreview {
        HStack(alignment: .top) {
            CategoryTile(String("Shoes"), image: nil, isSelected: true) {}
            CategoryTile(String("Fresh"), image: nil, badge: Text(verbatim: "NEW")) {}
            CategoryTile(String("Home and kitchen"), image: nil, isAvailable: false) {}
        }
        .frame(width: 380)
    }
}
