import NamusKitCore
import SwiftUI

/// A category to open, such as "Shoes" or "Home and kitchen", as a picture over its name on a card: in a grid of a
/// shop's departments, or a row of them over results.
///
/// The tile is one button: the app's picture, filling its shape, then its title under it, centred, wrapping onto as
/// many lines as it needs. A tap runs the app's action. Where the tile is the category shown, as in a row over
/// results, it takes the theme's selected look, as a selected chip does, and VoiceOver hears it as selected. While its
/// picture loads, or where it fails, the theme's placeholder shows, and the tile keeps every tap.
///
/// ```swift
/// CategoryTile("Shoes", image: shoes.image) { open(shoes) }
/// CategoryTile(Text(category.name), image: category.image, isSelected: category.id == shown) { show(category) }
/// ```
///
/// - States: normal; selected; picture loading or failed.
/// - Interactions: a tap opens the category.
///
/// VoiceOver reads it as one button by its title, selected while it's the category shown; the picture says nothing
/// the title doesn't, so it's hidden. The title wraps at every text size and the tile mirrors in right-to-left
/// languages. Its padding, the space under its picture and the picture's shape come from ``CategoryTileTokens``; the
/// card's look from the theme's card surface and corners.
///
/// It writes to the log under "ui.category-tile", at info: a person opening it. Never its title or its picture.
///
/// Don't use it for a product: that's a ``ProductCard``. Don't use it for a filter that narrows results: that's a
/// chip.
///
/// - Made of: a button in the ``CardSurfaceButtonStyle`` holding a ``LoadedImage`` in the card's shape and the title in
///   a text role.
/// - Used by: an app's departments, home screens and rows of categories over results.
public struct CategoryTile: View {
    private let title: Text
    private let image: ImageReference?
    private let isSelected: Bool
    private let action: () -> Void

    /// Creates a category tile titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: The category's name, such as "Shoes".
    ///   - image: Its picture; nil shows the theme's placeholder.
    ///   - isSelected: Whether it's the category shown; false by default.
    ///   - action: What a tap does, such as opening the category.
    public init(
        _ titleKey: LocalizedStringKey,
        image: ImageReference?,
        isSelected: Bool = false,
        action: @escaping () -> Void
    ) {
        self.init(Text(titleKey), image: image, isSelected: isSelected, action: action)
    }

    /// Creates a category tile titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        image: ImageReference?,
        isSelected: Bool = false,
        action: @escaping () -> Void
    ) {
        self.init(Text(titleResource), image: image, isSelected: isSelected, action: action)
    }

    /// Creates a category tile titled by a string shown as it is, such as a category's name from the app's data.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        image: ImageReference?,
        isSelected: Bool = false,
        action: @escaping () -> Void
    ) {
        self.init(Text(title), image: image, isSelected: isSelected, action: action)
    }

    /// Creates a category tile titled by a `Text` you have formatted or styled.
    public init(_ title: Text, image: ImageReference?, isSelected: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.image = image
        self.isSelected = isSelected
        self.action = action
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The tile.
    public var body: some View {
        let metrics = CategoryTileMetrics(theme.components.categoryTile, in: theme)
        Button {
            CategoryTileLook.open(events: CategoryTileEvents(log: log), action: action)
        } label: {
            VStack(spacing: metrics.spacing) {
                Color.clear
                    .aspectRatio(metrics.aspectRatio, contentMode: .fit)
                    .overlay {
                        LoadedImage(image, failure: .placeholder)
                    }
                    .clipShape(theme.corners.shape(for: .card))
                    .viewAccessibility(.hidden)
                title
                    .textRole(.label)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(metrics.padding)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.cardSurface(isSelected: isSelected))
        .viewAccessibility(CategoryTileLook.accessibility(isSelected: isSelected))
    }
}

#Preview {
    ThemesPreview {
        HStack(alignment: .top) {
            CategoryTile(String("Shoes"), image: nil, isSelected: true) {}
            CategoryTile(String("Home and kitchen"), image: nil) {}
        }
        .frame(width: 260)
    }
}
