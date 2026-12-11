import SwiftUI

/// A round picture of a person or a group: a photo when there is one, over initials or a symbol on a colour of
/// their own.
///
/// The colour comes from a seed (the name, unless you pass a stable identifier), so the same person always gets the
/// same colour, the same hue their name and quotes take from ``ResolvedTheme/personColor(seed:on:)``. The theme
/// decides the shades: the initials read on the circle at least as well as the theme's text does, at WCAG AA, AAA
/// with Increase Contrast and in the high-contrast family, and they're in the brand's type, sized to fill the circle.
/// The colours follow the appearance they're drawn in.
///
/// ```swift
/// Avatar("Ada Lovelace")
/// Avatar("Ada Lovelace", image: photo, colorSeed: user.id, size: .large)
/// Avatar("Design team", systemImage: "person.3.fill")
/// ```
///
/// It takes a photo that's already loaded, and never loads one: a view that loads images through the app's
/// ``ImageLoader`` gives it the photo once it arrives, and the initials show until then.
///
/// VoiceOver reads the name, as an image; an avatar without a name is decoration and is hidden from VoiceOver, and so
/// is one whose name the view around it already says, as a ``ListRow``'s title does. The avatar only draws, and writes
/// nothing to the log.
///
/// Don't use it for something that isn't a person or a group, such as a product: that's a picture, not an avatar.
///
/// - Made of: a circle in the person's colours, their initials or an ``Icon``, and the photo it's given.
/// - Used by: ``ListRow``'s leading content, ``AvatarStack``, ``ReceiptRow``, ``SharedContactCard``, and an app's
///   people.
public struct Avatar: View {
    /// The person's or group's name: what the molecules that show several avatars, such as a stack of faces, read
    /// for the avatars they show.
    let name: String
    private let image: Image?
    private let systemImage: String?
    private let colorSeed: String?
    /// How large the circle is: what the molecules that add to an avatar, such as its presence dot, size their parts
    /// by.
    let size: Size

    /// Creates an avatar showing `image`, or the initials of `name` until there is one.
    ///
    /// - Parameters:
    ///   - name: The person's or group's name: the initials, and what VoiceOver reads.
    ///   - image: A photo, already loaded, drawn over the initials and filling the circle.
    ///   - colorSeed: What picks the colour; pass a stable identifier when names can change. The name by default.
    ///   - size: How large the circle is.
    public init(_ name: String, image: Image? = nil, colorSeed: String? = nil, size: Size = .medium) {
        self.name = name
        self.image = image
        systemImage = nil
        self.colorSeed = colorSeed
        self.size = size
    }

    /// Creates an avatar showing an SF Symbol, such as one for a group.
    ///
    /// - Parameters:
    ///   - name: What VoiceOver reads.
    ///   - systemImage: The SF Symbol to show.
    ///   - colorSeed: What picks the colour. The name by default.
    ///   - size: How large the circle is.
    public init(_ name: String, systemImage: String, colorSeed: String? = nil, size: Size = .medium) {
        self.name = name
        image = nil
        self.systemImage = systemImage
        self.colorSeed = colorSeed
        self.size = size
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.avatarsNamedAround) private var isNamedAround
    @TextScale(relativeTo: .body) private var textScale

    /// The avatar.
    public var body: some View {
        let colors = theme.personColors(seed: colorSeed ?? name)
        let initials = systemImage == nil ? AvatarLook.initials(from: name) : ""
        let diameter = size.diameter(density: theme.density, textScale: textScale)
        ZStack {
            Circle()
                .fill(colors.background)
            AvatarMark(initials: initials, systemImage: systemImage, diameter: diameter)
                .foregroundStyle(colors.foreground)
            if let image {
                image
                    .resizable()
                    .scaledToFill()
                    .frame(width: diameter, height: diameter)
                    .clipShape(Circle())
            }
        }
        .frame(width: diameter, height: diameter)
        .viewAccessibility(AvatarLook.accessibility(name: name, isNamedAround: isNamedAround))
    }
}

/// The initials or symbol in an avatar's circle, in the brand's type; a person's silhouette when a name has no
/// initials.
struct AvatarMark: View {
    let initials: String
    let systemImage: String?
    let diameter: CGFloat

    var body: some View {
        if initials.isEmpty {
            // The icon takes the font around it, sized to the circle, and the person's text colour.
            Icon(systemImage: systemImage ?? AvatarLook.placeholderSymbol, coloring: .inherited)
                .textLook(AvatarLook.mark(pointSize: diameter * AvatarLook.symbolScale))
        } else {
            Text(verbatim: initials)
                .textLook(AvatarLook.mark(pointSize: diameter * AvatarLook.initialsScale))
                .lineLimit(1)
                .minimumScaleFactor(AvatarLook.minimumInitialsScale)
                .padding(.horizontal, diameter * AvatarLook.initialsInset)
        }
    }
}

extension Avatar {
    /// How large an avatar is: one of the sizes for where avatars usually sit, which follow the theme's density and
    /// grow with Dynamic Type up to half as large again, or a fixed diameter.
    ///
    /// ```swift
    /// Avatar(contact.name, size: .large)
    /// Avatar(contact.name, size: .custom(diameter: 72))
    /// ```
    public enum Size: Sendable, Hashable {
        /// 28 points at the regular density and text size: beside a line of text.
        case small
        /// 40 points: in a list row.
        case medium
        /// 56 points: in a prominent row or a card.
        case large
        /// 88 points: at the top of a profile.
        case extraLarge
        /// Exactly `diameter` points across, whatever the density and the text size: for a layout that fixes the
        /// circle, such as a photo-sized header. A negative diameter draws nothing.
        case custom(diameter: CGFloat)

        /// The circle's diameter at the regular density and text size.
        var standardDiameter: CGFloat {
            switch self {
            case .small: 28
            case .medium: 40
            case .large: 56
            case .extraLarge: 88
            case .custom(let diameter): max(diameter, 0)
            }
        }

        /// The named size this one draws as: itself, or for a custom diameter the named size nearest it, so what sits
        /// on an avatar, such as a presence dot, is sized by the four named sizes alone.
        var named: Size {
            guard case .custom(let diameter) = self else { return self }
            let named: [Size] = [.small, .medium, .large, .extraLarge]
            return named.min { abs($0.standardDiameter - diameter) < abs($1.standardDiameter - diameter) } ?? .medium
        }

        /// The circle's diameter at `density` while text is drawn at `textScale` times its default size: a named
        /// size scaled by the density onto the 2-point grid, then grown with the text up to
        /// ``AvatarLook/growth``'s limit; a custom one as it is.
        func diameter(density: Theme.Density, textScale: CGFloat) -> CGFloat {
            if case .custom = self {
                return standardDiameter
            }
            return AvatarLook.growth.scaled(Spacing.onGrid(standardDiameter * density.scale), textScale: textScale)
        }
    }
}

extension EnvironmentValues {
    /// Whether the view around the avatars here already says their names, as a ``ListRow``'s title says the name of
    /// the avatar before it, so VoiceOver skips them rather than say a name twice.
    @Entry var avatarsNamedAround = false
}

/// What an avatar draws inside its circle and what VoiceOver hears of it: its component tokens, its initials, and its
/// accessibility.
enum AvatarLook {
    /// How far a named size grows with Dynamic Type: with the text, up to half as large again, so a row's avatar
    /// keeps room for its words.
    static let growth = DynamicTypeGrowth.halfAgain
    /// The initials' size, as a share of the circle's diameter.
    static let initialsScale: CGFloat = 0.4
    /// A symbol's size, as a share of the circle's diameter: a little larger than initials, which are wider.
    static let symbolScale: CGFloat = 0.42
    /// The space kept either side of the initials, as a share of the diameter, so two wide letters don't touch the
    /// circle's edge.
    static let initialsInset: CGFloat = 0.1
    /// How far initials shrink to fit before they're cut.
    static let minimumInitialsScale: CGFloat = 0.5
    /// The look of the initials or symbol at `pointSize`: a label's weight, in the person's colour, which the avatar
    /// gives them.
    static func mark(pointSize: CGFloat) -> TextLook {
        TextLook(.label, pointSize: pointSize, coloring: .inherited)
    }
    /// The symbol for a name without initials: a person's silhouette.
    static let placeholderSymbol = "person.fill"

    /// What VoiceOver hears of an avatar for `name`: one element, the name, as an image. An avatar without a name is
    /// decoration, which VoiceOver skips, and so is one whose name the view around it already says
    /// (`isNamedAround`), which would say it twice.
    static func accessibility(name: String, isNamedAround: Bool = false) -> ViewAccessibility {
        ViewAccessibility(
            isHidden: name.isEmpty || isNamedAround,
            element: .ignoringParts,
            label: .words(.given(Text(verbatim: name))),
            traits: .isImage
        )
    }

    /// Up to two initials: the first letter, digit or emoji of the first two words of `name`, upper-cased. Words are
    /// separated by spaces, hyphens, underscores and full stops. Empty when the name has none.
    static func initials(from name: String) -> String {
        let words = name.split { $0.isWhitespace || $0 == "-" || $0 == "_" || $0 == "." }
        let letters = words.compactMap { word in
            word.first { $0.isLetter || $0.isNumber || $0.isEmoji }
        }
        return letters.prefix(2).map { String($0).uppercased() }.joined()
    }
}

private extension Character {
    /// Whether the character is drawn as an emoji.
    var isEmoji: Bool {
        let scalars = unicodeScalars
        // An emoji either presents as one by default, or is a sequence (a ZWJ family, a flag, a keycap).
        return scalars.contains { $0.properties.isEmojiPresentation }
            || (scalars.count > 1 && scalars.contains { $0.properties.isEmoji })
    }
}

#Preview("Avatar") {
    ThemesPreview {
        Avatar("Ada Lovelace", size: .small)
        Avatar("Ada Lovelace")
        Avatar("Grace Hopper", colorSeed: "person-2", size: .large)
        Avatar("Design team", systemImage: "person.3.fill")
        Avatar("", size: .small)
        Avatar("Ada Lovelace", size: .custom(diameter: 64))
    }
}
