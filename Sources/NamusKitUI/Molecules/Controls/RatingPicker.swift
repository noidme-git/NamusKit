import NamusKitCore
import SwiftUI

/// A row of rating symbols people rate something with: a tap on a star sets that many, a drag across the row sets the
/// star under the finger, and a tap on the star already chosen clears the rating.
///
/// ```swift
/// @State private var stars = 0
///
/// RatingPicker(selection: $stars)                          // "Rating", five stars
/// RatingPicker("Delivery", selection: $delivery, maximum: 5)
/// RatingPicker(selection: $hearts, systemImage: "heart")
/// RatingPicker(selection: $stars, labels: words)            // the app's word for each rating, under the stars
/// ```
///
/// The rating is a whole number from 0, no rating, to `maximum`; a value outside that range shows as the nearest end.
/// The chosen symbols are full in the tone its ``RatingPickerTokens`` give (warning's amber by default) and the rest
/// are outlines, so the rating shows by shape as well as colour; a change of rating fills or empties them with the
/// theme's quick motion. The symbols grow with the text up to the second accessibility size, so five keep to a
/// phone's width at every text size. Disabled, it's drawn at the theme's disabled opacity and takes no input. Each
/// star a person moves the rating to plays the theme's selection haptic; a rating the app sets, such as a saved one
/// loading, plays none.
///
/// Given `labels`, the app's words for its ratings, one for each from a single star up, it shows the word for the
/// rating under the stars, at their leading edge, in the theme's quieter text: none before a rating is chosen, and
/// none for a rating past the words given. It keeps room for its longest word all the time, so nothing below it moves
/// as the word changes, and a word longer than the picker's width wraps onto more lines. Words past the last star are
/// left out, as no rating shows them.
///
/// VoiceOver reads it as one adjustable element, "Rating, 3 of 5", or "Rating, No rating", and a swipe up or down
/// moves the rating a star; a double tap does nothing, so it never sets a rating by chance. The rating's word follows
/// its value, "Rating, 4 of 5, Liked it". Given a title, it reads the title in place of "Rating", and Voice Control
/// answers to that name. A hardware keyboard and Full Keyboard Access
/// reach it, showing the theme's focus ring, and the arrow keys move it, mirrored in right-to-left languages. Each
/// symbol takes taps over at least ``HitArea/minimumSize`` across, and the row at least as high; a drag that starts on
/// the stars and goes up or down scrolls the screen and leaves the rating alone. The symbols fill from the leading
/// edge, the right in right-to-left languages.
///
/// It writes to the log under "ui.rating-picker": at debug, each change of the rating, by a person or by the app; at
/// info, each rating a person gives or clears, with how they gave it (a tap, a drag, VoiceOver, the keyboard). It
/// writes the number of stars, never the title, the words or what's being rated.
///
/// Don't use it to show a rating people can't change, such as a product's average: that's a ``RatingIndicator``.
///
/// - Made of: a ``RatingSymbol`` for each position, each as wide as the minimum tap area, in a row the theme spaces,
///   taking touches and arrow keys as every control of positions does (`takesPositionTouches` and
///   `steppedByArrowKeys`), and the app's words under it with a ``TextMarkRoom`` below them.
/// - Used by: ``ReviewComposer``'s rating, and an app's review forms and feedback prompts.
public struct RatingPicker: View {
    private let title: ViewAccessibility.Words
    private let selection: Binding<Int>
    private let maximum: Int
    private let systemImage: String
    private let labels: [Text]

    /// Creates a rating picker VoiceOver calls "Rating".
    ///
    /// - Parameters:
    ///   - selection: The rating, from 0, no rating, to `maximum`.
    ///   - maximum: How many symbols there are; at least 1, 5 by default.
    ///   - systemImage: The SF Symbol each position is drawn as, by its outline's name: a star by default.
    ///   - labels: The app's word for each rating, from one star up, shown under the stars; none by default.
    public init(selection: Binding<Int>, maximum: Int = 5, systemImage: String = "star", labels: [Text] = []) {
        self.init(
            title: RatingPickerLook.defaultTitle,
            selection: selection,
            maximum: maximum,
            systemImage: systemImage,
            labels: labels
        )
    }

    /// Creates a rating picker named by a localized string from the app's main bundle, which VoiceOver reads and Voice
    /// Control answers to.
    public init(
        _ titleKey: LocalizedStringKey,
        selection: Binding<Int>,
        maximum: Int = 5,
        systemImage: String = "star",
        labels: [Text] = []
    ) {
        self.init(
            title: .given(Text(titleKey)),
            selection: selection,
            maximum: maximum,
            systemImage: systemImage,
            labels: labels
        )
    }

    /// Creates a rating picker named by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        selection: Binding<Int>,
        maximum: Int = 5,
        systemImage: String = "star",
        labels: [Text] = []
    ) {
        self.init(
            title: .given(Text(titleResource)),
            selection: selection,
            maximum: maximum,
            systemImage: systemImage,
            labels: labels
        )
    }

    /// Creates a rating picker named by a string as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        selection: Binding<Int>,
        maximum: Int = 5,
        systemImage: String = "star",
        labels: [Text] = []
    ) {
        self.init(
            title: .given(Text(title)),
            selection: selection,
            maximum: maximum,
            systemImage: systemImage,
            labels: labels
        )
    }

    /// Creates a rating picker named by a `Text` you have formatted.
    ///
    /// - Parameters:
    ///   - title: What's being rated, which VoiceOver reads and Voice Control answers to; it isn't drawn.
    ///   - selection: The rating, from 0, no rating, to `maximum`.
    ///   - maximum: How many symbols there are; at least 1, 5 by default.
    ///   - systemImage: The SF Symbol each position is drawn as, by its outline's name: a star by default.
    ///   - labels: The app's word for each rating, from one star up, such as "Hated it" to "Loved it", shown under
    ///     the stars and read after the rating; none by default. A rating past the words given shows none.
    public init(
        _ title: Text,
        selection: Binding<Int>,
        maximum: Int = 5,
        systemImage: String = "star",
        labels: [Text] = []
    ) {
        self.init(
            title: .given(title),
            selection: selection,
            maximum: maximum,
            systemImage: systemImage,
            labels: labels
        )
    }

    private init(
        title: ViewAccessibility.Words,
        selection: Binding<Int>,
        maximum: Int,
        systemImage: String,
        labels: [Text]
    ) {
        self.title = title
        self.selection = selection
        self.maximum = max(maximum, 1)
        self.systemImage = systemImage
        self.labels = labels
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentLog private var log
    @State private var moves = PositionMoves()

    /// The rating shown: the selection, kept from 0 to the maximum.
    private var rating: Int {
        RatingPickerLook.clamped(selection.wrappedValue, maximum: maximum)
    }

    /// The picker.
    public var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            stars
            if !labels.isEmpty {
                words
            }
        }
        .opacity(isEnabled ? 1 : theme.opacities.disabled)
        .viewAccessibility(accessibility) { (action: RatingPickerLook.Action) in
            switch action {
            case .step(let direction): step(direction, source: .accessibility)
            case .activate: break
            }
        }
        .haptic(.selection, trigger: moves)
        .onChange(of: rating) { _, rating in
            RatingPickerEvents(log: log).changed(to: rating)
        }
    }

    /// The row of symbols, which takes the touches and the arrow keys.
    private var stars: some View {
        let tokens = theme.components.ratingPicker
        return HStack(spacing: tokens.spacing(in: theme)) {
            ForEach(1...maximum, id: \.self) { position in
                RatingSymbol(
                    fill: position <= rating ? 1 : 0,
                    systemImage: systemImage,
                    tone: tokens.resolvedTone,
                    size: tokens.resolvedSymbolSize
                )
                .frame(minWidth: HitArea.minimumSize)
            }
        }
        .motion(.quick, value: rating)
        .takesPositionTouches(1...maximum, current: rating, tapped: tapped, scrubbed: scrubbed, ended: scrubEnded)
        .steppedByArrowKeys(isEnabled: isEnabled, in: RatingPickerLook.focusShape(in: theme)) { direction in
            step(direction, source: .keyboard)
        }
    }

    /// The app's words under the stars, one for each star: each laid out, so the picker keeps room for the longest,
    /// and only the rating's shown, with room under them for the marks some scripts draw below the line. A word past
    /// the last star can never show, so it's left out and takes no room. Each word is known by the rating it names,
    /// which never changes.
    private var words: some View {
        ZStack(alignment: .leading) {
            ForEach(Array(zip(1...maximum, labels)), id: \.0) { position, label in
                label
                    .textLook(RatingPickerLook.wordLook)
                    .opacity(position == rating ? 1 : 0)
            }
        }
        .textMarkRoom(.bottom)
    }

    /// What VoiceOver hears of the picker now.
    private var accessibility: ViewAccessibility {
        RatingPickerLook.accessibility(
            title: title,
            rating: rating,
            maximum: maximum,
            word: RatingPickerLook.word(for: rating, in: labels)
        )
    }

    /// A tap on the star at `position`: that many stars, or none if it's the star already chosen.
    private func tapped(_ position: Int) {
        rate(RatingPickerLook.ratingAfterTap(on: position, current: rating), from: rating, source: .tap)
    }

    /// A drag across the stars passed over the star at `position`: the rating follows the finger.
    private func scrubbed(_ position: Int) {
        moves.move(selection, to: position)
    }

    /// A drag across the stars ended: the rating it ended on is the person's, against the one before it began.
    private func scrubEnded(_ scrub: PositionScrub.Ended) {
        rate(scrub.to, from: scrub.from, source: .drag)
    }

    /// Moves the rating a star in `direction`, from VoiceOver or the keyboard.
    private func step(_ direction: StepDirection, source: RatingPickerEvents.Source) {
        guard isEnabled else { return }
        rate(PositionInput.stepped(rating, direction, in: 0...maximum), from: rating, source: source)
    }

    /// What a person's rating does: sets the selection to `rating`, counting the move for the haptic where that
    /// changes it, and writes it against `previous`, the rating before they acted.
    private func rate(_ rating: Int, from previous: Int, source: RatingPickerEvents.Source) {
        moves.move(selection, to: rating)
        RatingPickerEvents(log: log).personRated(rating, from: previous, source: source)
    }
}

/// A rating picker's rules and what VoiceOver hears of it: pure value code, which writes nothing to the log.
enum RatingPickerLook {
    /// What an accessibility action asks of a rating picker.
    enum Action: Hashable, Sendable {
        /// A swipe up or down: a star more or fewer.
        case step(StepDirection)
        /// A double tap: nothing, so a rating is never set by chance.
        case activate
    }

    /// The shape the focus ring follows around the control: the theme's small controls'.
    static func focusShape(in theme: ResolvedTheme) -> SurfaceShape {
        theme.corners.smallControl
    }

    /// How the app's word for the rating looks under the stars: the theme's quieter supporting text.
    static let wordLook = TextLook(.secondary)

    /// The app's word for `rating` among `labels`, the first for one star: nil before a rating is chosen, or for a
    /// rating past the words given.
    static func word(for rating: Int, in labels: [Text]) -> Text? {
        labels.indices.contains(rating - 1) ? labels[rating - 1] : nil
    }

    /// "Rating": what VoiceOver calls a picker given no title.
    static var defaultTitle: ViewAccessibility.Words {
        .kit(LocalizedStringResource(
            "Rating",
            bundle: #bundle,
            comment: "VoiceOver's name for stars people rate something with; its value is the rating, such as 3 of 5."
        ))
    }

    /// `value` kept from 0 to `maximum`.
    static func clamped(_ value: Int, maximum: Int) -> Int {
        min(max(value, 0), maximum)
    }

    /// The rating after a tap on the star at `position` while the rating is `current`: that star, or no rating if it's
    /// the star already chosen.
    static func ratingAfterTap(on position: Int, current: Int) -> Int {
        position == current ? 0 : position
    }

    /// What VoiceOver hears of a picker named `title` at `rating` of `maximum`: one adjustable element, its title,
    /// then "3 of 5" or "No rating", and the app's `word` for the rating after it where there's one; a swipe moves
    /// it, a double tap does nothing, and Voice Control answers to its title. The stars inside it take the taps, over
    /// at least the minimum area (``PositionInputLook/target``).
    static func accessibility(
        title: ViewAccessibility.Words,
        rating: Int,
        maximum: Int,
        word: Text? = nil
    ) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(title),
            value: value(rating: rating, maximum: maximum, word: word),
            activation: ViewAccessibility.ActionValue(Action.activate),
            adjustment: ViewAccessibility.Adjustment(
                increment: Action.step(.increment),
                decrement: Action.step(.decrement)
            ),
            inputLabels: [title]
        )
    }

    /// "3 of 5", then the app's `word` for it, "3 of 5, It was fine", where there's one; or "No rating" at 0.
    static func value(rating: Int, maximum: Int, word: Text? = nil) -> ViewAccessibility.Words {
        guard rating > 0 else {
            return .kit(LocalizedStringResource(
                "No rating",
                bundle: #bundle,
                comment: "VoiceOver's value for stars people rate something with, before they've chosen any."
            ))
        }
        let position = PositionWords.ofTotal(rating, maximum)
        guard let word, let spoken = SpokenList.joined([Text(position), word]) else { return .kit(position) }
        return .given(spoken)
    }
}

#Preview("Rating picker") {
    ThemesPreview {
        RatingPicker(selection: .constant(0))
        RatingPicker(selection: .constant(3))
        RatingPicker(String("Delivery"), selection: .constant(5), systemImage: "heart")
        RatingPicker(selection: .constant(2)).disabled(true)
        RatingPicker(selection: .constant(4))
            .componentTokens(\.ratingPicker, RatingPickerTokens(symbolSize: .display, tone: .accent))
        RatingPicker(
            selection: .constant(4),
            labels: ["Hated it", "Disliked it", "It was fine", "Liked it", "Loved it"].map { Text(verbatim: $0) }
        )
    }
}
