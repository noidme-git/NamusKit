import SwiftUI

/// A few faces, overlapping in a row, and a count of the rest: who liked something, who's in a group, who's going.
///
/// The first face sits at the leading edge, over the next, and each is parted from the one it covers by a cut-out in
/// the colour of the surface the stack sits on. At most `maximum` faces show; the people past them are counted in a
/// ``Badge`` at the trailing end, such as "+3", which counts the `total` the app gives where it shows only some of
/// them, such as the first three of 120 likes. How far the faces overlap, the cut-out's surface and the count's tone
/// come from ``AvatarStackTokens``; a kit view that holds a stack and knows the surface under it, such as a
/// ``PollCard`` given a bubble's, gives the cut-outs that surface instead. Each face is the app's ``Avatar``, at the
/// size it gives, and the stack grows with Dynamic Type as they do.
///
/// ```swift
/// AvatarStack(going.map { Avatar($0.name, image: $0.photo, size: .small) }, maximum: 3)
/// AvatarStack(likers, total: post.likeCount, label: Text("Liked by \(post.likeCount)"))
/// ```
///
/// VoiceOver reads it as one element: the app's label, such as "You and Asha" or "Liked by 5", or else the names of
/// the faces shown and how many more, "Ada Lovelace, Grace Hopper, 3 more people". It isn't a control; put it in a
/// button for one that opens the list of people.
///
/// It only draws what it's given, and writes nothing to the log.
///
/// Don't use it to show one person: that's an ``Avatar``. Don't use it for a count with no faces: that's a
/// ``CountText``.
///
/// - Made of: ``Avatar``s, each over a cut-out in a surface's colour, and a ``Badge`` counting the rest.
/// - Used by: ``CelebrationOverlay``'s faces,
///   ``PollCard``'s voters, and an app's likes, group headers, event attendees and "also viewed" rows.
public struct AvatarStack: View {
    private let avatars: [Avatar]
    private let maximum: Int
    private let total: Int?
    private let label: Text?
    private let surface: SurfaceRole?

    /// Creates a stack of faces.
    ///
    /// - Parameters:
    ///   - avatars: The faces, first first.
    ///   - maximum: The most faces shown; at least one. Three by default.
    ///   - total: How many people there are in all, where `avatars` holds only some of them; nil, the default, for
    ///     as many as `avatars` holds.
    ///   - label: What VoiceOver reads, such as "Liked by 5"; nil, the default, for the names and how many more.
    public init(_ avatars: [Avatar], maximum: Int = 3, total: Int? = nil, label: Text? = nil) {
        self.init(avatars, maximum: maximum, total: total, label: label, on: nil)
    }

    /// Creates a stack of faces on `surface`, where the kit view that holds it knows the surface under it, such as a
    /// poll card's in a bubble: the cut-outs are drawn in it, over the tokens' surface. Nil keeps the tokens'.
    init(_ avatars: [Avatar], maximum: Int = 3, total: Int? = nil, label: Text? = nil, on surface: SurfaceRole?) {
        self.avatars = avatars
        self.maximum = max(maximum, 1)
        self.total = total
        self.label = label
        self.surface = surface
    }

    /// Creates a stack of faces read by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - avatars: The faces, first first.
    ///   - maximum: The most faces shown; at least one.
    ///   - total: How many people there are in all; nil for as many as `avatars` holds.
    ///   - labelKey: What VoiceOver reads.
    public init(_ avatars: [Avatar], maximum: Int = 3, total: Int? = nil, label labelKey: LocalizedStringKey) {
        self.init(avatars, maximum: maximum, total: total, label: Text(labelKey))
    }

    /// Creates a stack of faces read by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ avatars: [Avatar],
        maximum: Int = 3,
        total: Int? = nil,
        label labelResource: LocalizedStringResource
    ) {
        self.init(avatars, maximum: maximum, total: total, label: Text(labelResource))
    }

    /// Creates a stack of faces read by a string shown as it is.
    @_disfavoredOverload
    public init<Label: StringProtocol>(_ avatars: [Avatar], maximum: Int = 3, total: Int? = nil, label: Label) {
        self.init(avatars, maximum: maximum, total: total, label: Text(label))
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    @TextScale(relativeTo: .body) private var textScale

    /// The stack.
    public var body: some View {
        let tokens = theme.components.avatarStack
        let layout = AvatarStackLayout(count: avatars.count, maximum: maximum, total: total)
        let shown = Array(avatars.prefix(layout.shown))
        let diameter = shown.first?.size.diameter(density: theme.density, textScale: textScale) ?? 0
        let cutOut = AvatarStackLook.cutOutWidth(theme.borders).points(displayScale: displayScale)
        let cutOutSurface = SurfaceRequest(role: AvatarStackLook.cutOutSurface(on: surface, tokens: tokens))
        HStack(spacing: -AvatarStackLook.overlap(tokens, diameter: diameter)) {
            ForEach(shown.indices, id: \.self) { index in
                shown[index]
                    .padding(cutOut)
                    .background {
                        Color.clear.surface(cutOutSurface, in: SurfaceShape.circle)
                    }
                    .zIndex(Double(shown.count - index))
            }
            if layout.overflow > 0 {
                Badge(AvatarStackLook.overflowText(layout.overflow), tone: tokens.overflowTone ?? .accent)
                    .padding(cutOut)
                    .background {
                        Color.clear.surface(cutOutSurface, in: SurfaceShape.capsule)
                    }
            }
        }
        .viewAccessibility(AvatarStackLook.accessibility(
            names: shown.map(\.name),
            overflow: layout.overflow,
            label: label
        ))
    }
}

/// How many faces a stack shows, and how many people it counts past them.
struct AvatarStackLayout: Equatable {
    /// The faces shown.
    let shown: Int
    /// The people counted past them.
    let overflow: Int

    /// The layout of `count` faces, at most `maximum` shown, among `total` people where the app gives a total; a total
    /// below the faces given counts as the faces.
    init(count: Int, maximum: Int, total: Int?) {
        let count = max(count, 0)
        shown = min(count, max(maximum, 1))
        overflow = max(max(total ?? count, count) - shown, 0)
    }
}

/// What an avatar stack draws between its faces, and what VoiceOver hears of it.
enum AvatarStackLook {
    /// How much of a face the next covers unless the tokens say: a third of its width.
    static let standardOverlap: CGFloat = 1.0 / 3
    /// The most of a face the next may cover, so each still shows.
    static let maximumOverlap: CGFloat = 0.6

    /// How far each face slides under the one before, in points, for faces `diameter` points across: the tokens'
    /// share, or a third, kept from 0 to ``maximumOverlap``.
    static func overlap(_ tokens: AvatarStackTokens, diameter: CGFloat) -> CGFloat {
        let share = TokenSafety.share(tokens.overlap ?? standardOverlap)
        return min(share, maximumOverlap) * max(diameter, 0)
    }

    /// The surface the cut-out around each face is drawn in: the one under the stack where the view holding it gives
    /// it, else the tokens', else the screen's background.
    static func cutOutSurface(on surface: SurfaceRole?, tokens: AvatarStackTokens) -> SurfaceRole {
        surface ?? tokens.cutOutSurface ?? .background
    }

    /// The width of the cut-out around each face: the theme's emphasized edge, which is at least thin, as the presence
    /// dot's is.
    static func cutOutWidth(_ borders: Theme.Borders) -> Theme.BorderWidth {
        borders.emphasized
    }

    /// The count of the people not shown, with a plus: "+3", in the locale's digits.
    static func overflowText(_ overflow: Int) -> Text {
        Text(overflow, format: .number.sign(strategy: .always()))
    }

    /// What VoiceOver hears of the stack: one element, read by the app's `label`; or else by the `names` of the faces
    /// shown, each after the last with a pause, and how many more there are.
    static func accessibility(names: [String], overflow: Int, label: Text?) -> ViewAccessibility {
        if let label {
            return ViewAccessibility(element: .ignoringParts, label: .words(.given(label)))
        }
        var parts = names.filter { !$0.isEmpty }.map { Text(verbatim: $0) }
        if overflow > 0 {
            parts.append(Text(KitWords.morePeople(overflow)))
        }
        guard let words = SpokenList.joined(parts) else {
            return .hidden
        }
        return ViewAccessibility(element: .ignoringParts, label: .words(.given(words)))
    }
}

#Preview("Avatar stack") {
    ThemesPreview {
        AvatarStack([Avatar("Ada Lovelace", size: .small), Avatar("Grace Hopper", size: .small)])
        AvatarStack(
            ["Ada Lovelace", "Grace Hopper", "Alan Turing", "Katherine Johnson", "Edsger Dijkstra"].map {
                Avatar($0, size: .small)
            },
            maximum: 3
        )
        AvatarStack([Avatar("Ada Lovelace"), Avatar("Grace Hopper")], total: 120, label: String("Liked by 120"))
    }
}
