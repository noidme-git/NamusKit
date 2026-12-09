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
/// VoiceOver reads the name, as an image; an avatar without a name is decoration and is hidden from VoiceOver. The
/// avatar only draws, and writes nothing to the log.
///
/// Don't use it for something that isn't a person or a group, such as a product: that's a picture, not an avatar.
///
/// - Made of: a circle in the person's colours, their initials or an ``Icon``, and the photo it's given.
/// - Used by: ``ListRow``'s leading content, and an app's people.
public struct Avatar: View {
    private let name: String
    private let image: Image?
    private let systemImage: String?
    private let colorSeed: String?
    private let size: AvatarSize

    /// Creates an avatar showing `image`, or the initials of `name` until there is one.
    ///
    /// - Parameters:
    ///   - name: The person's or group's name: the initials, and what VoiceOver reads.
    ///   - image: A photo, already loaded, drawn over the initials and filling the circle.
    ///   - colorSeed: What picks the colour; pass a stable identifier when names can change. The name by default.
    ///   - size: How large the circle is.
    public init(_ name: String, image: Image? = nil, colorSeed: String? = nil, size: AvatarSize = .medium) {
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
    public init(_ name: String, systemImage: String, colorSeed: String? = nil, size: AvatarSize = .medium) {
        self.name = name
        image = nil
        self.systemImage = systemImage
        self.colorSeed = colorSeed
        self.size = size
    }

    @Environment(\.resolvedTheme) private var theme

    /// The avatar.
    public var body: some View {
        let colors = theme.avatarColors(seed: colorSeed ?? name)
        let initials = systemImage == nil ? AvatarLook.initials(from: name) : ""
        let diameter = size.diameter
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
        .viewAccessibility(AvatarLook.accessibility(name: name))
    }
}

/// The initials or symbol in an avatar's circle, in the brand's type; a person's silhouette when a name has no
/// initials.
private struct AvatarMark: View {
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

/// How large an avatar is: one of the sizes for where avatars usually sit, or any diameter.
///
/// ```swift
/// Avatar(contact.name, size: .large)
/// Avatar(contact.name, size: AvatarSize(diameter: 72))
/// ```
public struct AvatarSize: Sendable, Hashable {
    /// The circle's diameter, in points.
    public var diameter: CGFloat

    /// A size `diameter` points across.
    public init(diameter: CGFloat) {
        self.diameter = diameter
    }

    /// 28 points: beside a line of text.
    public static let small = AvatarSize(diameter: 28)
    /// 40 points: in a list row.
    public static let medium = AvatarSize(diameter: 40)
    /// 56 points: in a prominent row or a card.
    public static let large = AvatarSize(diameter: 56)
    /// 88 points: at the top of a profile.
    public static let extraLarge = AvatarSize(diameter: 88)
}

/// What an avatar draws inside its circle and what VoiceOver hears of it: its component tokens, its initials, and its
/// accessibility.
enum AvatarLook {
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

    /// What VoiceOver hears of an avatar for `name`: one element, the name, as an image; an avatar without a name is
    /// decoration, which VoiceOver skips.
    static func accessibility(name: String) -> ViewAccessibility {
        ViewAccessibility(
            isHidden: name.isEmpty,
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

/// An avatar's colours for one hue in one appearance: the person's quiet surface for the circle, and their colour on
/// it for the initials or symbol, as ``PersonColor`` works them out for every view that draws a person.
struct AvatarColors: Hashable, Sendable {
    /// The circle.
    let background: SRGBColor
    /// The initials or symbol on it.
    let foreground: SRGBColor

    /// The colours of `hue`, in whole degrees, in `appearance`, the initials reading on the circle at `requirement`,
    /// the theme's text contrast there.
    init(hue: Int, appearance: Appearance, reaching requirement: ContrastRequirement) {
        background = PersonColor.surface(hue: hue, in: appearance)
        foreground = PersonColor.color(hue: hue, on: [background], in: appearance, reaching: requirement)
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
