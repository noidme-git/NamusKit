import SwiftUI

/// A round picture of a person or a group: a photo when there is one, over initials or a symbol on a colour of
/// their own.
///
/// The colour comes from a seed (the name, unless you pass a stable identifier), so the same person always gets the
/// same colour, the same hue their name and quotes take from ``ResolvedTheme/personColor(seed:on:)``, and the
/// initials read on it at WCAG AA, or AAA with Increase Contrast. The colours follow the appearance they're drawn in,
/// as the theme's do. VoiceOver reads the name; an avatar without a name is decoration and is hidden from VoiceOver.
///
/// ```swift
/// Avatar("Ada Lovelace")
/// Avatar("Ada Lovelace", image: photo, colorSeed: user.id, size: .large)
/// Avatar("Design team", systemImage: "person.3.fill")
/// ```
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
    ///   - image: A photo, drawn over the initials and filling the circle.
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

    /// The avatar.
    public var body: some View {
        let hue = PersonColor.hue(for: colorSeed ?? name)
        let initials = systemImage == nil ? AvatarColors.initials(from: name) : ""
        let diameter = size.diameter
        ZStack {
            Circle()
                .fill(AvatarColorTable.background(hue: hue))
            AvatarMark(initials: initials, systemImage: systemImage, diameter: diameter)
                .foregroundStyle(AvatarColorTable.foreground(hue: hue))
            if let image {
                image
                    .resizable()
                    .scaledToFill()
                    .frame(width: diameter, height: diameter)
                    .clipShape(Circle())
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityAddTraits(.isImage)
        .accessibilityHidden(name.isEmpty)
    }
}

/// The initials or symbol in an avatar's circle; a person's silhouette when a name has no initials.
private struct AvatarMark: View {
    let initials: String
    let systemImage: String?
    let diameter: CGFloat

    var body: some View {
        if initials.isEmpty {
            Image(systemName: systemImage ?? "person.fill")
                .font(.system(size: diameter * 0.42, weight: .semibold))
        } else {
            Text(verbatim: initials)
                .font(.system(size: diameter * 0.4, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, diameter * 0.1)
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

/// An avatar's colours and initials, worked out from its seed and name.
struct AvatarColors: Hashable {
    /// The circle.
    let background: SRGBColor
    /// The initials or symbol on it.
    let foreground: SRGBColor

    /// The colours for `seed` in `appearance`, from the appearance's table.
    init(seed: String, appearance: Appearance) {
        self = AvatarColorTable.colors(hue: PersonColor.hue(for: seed), in: appearance)
    }

    /// The colours for `hue`, in whole degrees, in `appearance`: the person's quiet surface for the circle, and their
    /// colour on it for the initials, as ``PersonColor`` works them out for every view that draws a person.
    init(hue: Int, appearance: Appearance) {
        background = PersonColor.surface(hue: hue, in: appearance)
        foreground = PersonColor.color(hue: hue, on: [background], in: appearance)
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

/// The avatar colours of every hue, one table for each appearance.
///
/// Finding initials that read on a circle is a search, and an avatar's `body` runs whenever its parent updates, so
/// each table is worked out once, the first time an avatar is drawn in its appearance, and kept. The tables are
/// constants: they depend on nothing but the hue and the appearance.
enum AvatarColorTable {
    private static let light = colors(in: .light)
    private static let dark = colors(in: .dark)
    private static let lightIncreasedContrast = colors(in: Appearance(colorScheme: .light, contrast: .increased))
    private static let darkIncreasedContrast = colors(in: Appearance(colorScheme: .dark, contrast: .increased))

    /// The circle's colour for `hue`, in whole degrees from 0 to 359, following the appearance it's drawn in.
    static func background(hue: Int) -> Color {
        Color(AdaptiveColor(values: AppearanceValues { colors(hue: hue, in: $0).background }))
    }

    /// The colour of the initials or symbol for `hue`, following the appearance it's drawn in.
    static func foreground(hue: Int) -> Color {
        Color(AdaptiveColor(values: AppearanceValues { colors(hue: hue, in: $0).foreground }))
    }

    /// The colours of `hue`, in whole degrees from 0 to 359, in `appearance`.
    static func colors(hue: Int, in appearance: Appearance) -> AvatarColors {
        let table = switch (appearance.isDark, appearance.isIncreasedContrast) {
        case (false, false): light
        case (true, false): dark
        case (false, true): lightIncreasedContrast
        case (true, true): darkIncreasedContrast
        }
        return table[hue]
    }

    /// Every hue's colours in `appearance`.
    private static func colors(in appearance: Appearance) -> [AvatarColors] {
        (0..<360).map { AvatarColors(hue: $0, appearance: appearance) }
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
