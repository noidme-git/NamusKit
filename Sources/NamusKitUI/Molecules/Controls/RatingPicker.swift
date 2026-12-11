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
/// ```
///
/// The rating is a whole number from 0, no rating, to `maximum`; a value outside that range shows as the nearest end.
/// The chosen symbols are full in the tone its ``RatingPickerTokens`` give (warning's amber by default) and the rest
/// are outlines, so the rating shows by shape as well as colour. Disabled, it's drawn at the theme's disabled opacity
/// and takes no input. Each change plays the theme's selection haptic.
///
/// VoiceOver reads it as one adjustable element, "Rating, 3 of 5", or "Rating, No rating", and a swipe up or down
/// moves the rating a star; a double tap does nothing, so it never sets a rating by chance. Given a title, it reads
/// the title in place of "Rating", and Voice Control answers to that name. A hardware keyboard and Full Keyboard Access
/// reach it, showing the theme's focus ring, and the arrow keys move it, mirrored in right-to-left languages; it takes
/// taps over at least ``HitArea/minimumSize``. The symbols fill from the leading edge, the right in right-to-left
/// languages.
///
/// It writes to the log under "ui.rating-picker": at debug, each change of the rating, by a person or by the app; at
/// info, each rating a person gives or clears, with how they gave it (a tap, a drag, VoiceOver, the keyboard). It
/// writes the number of stars, never the title or what's being rated.
///
/// Don't use it to show a rating people can't change, such as a product's average: that's a row of
/// ``RatingSymbol``s with the average in words.
///
/// - Made of: a ``RatingSymbol`` for each position, in a row the theme spaces.
/// - Used by: an app's review forms and feedback prompts.
public struct RatingPicker: View {
    private let title: ViewAccessibility.Words
    private let selection: Binding<Int>
    private let maximum: Int
    private let systemImage: String

    /// Creates a rating picker VoiceOver calls "Rating".
    ///
    /// - Parameters:
    ///   - selection: The rating, from 0, no rating, to `maximum`.
    ///   - maximum: How many symbols there are; at least 1, 5 by default.
    ///   - systemImage: The SF Symbol each position is drawn as, by its outline's name: a star by default.
    public init(selection: Binding<Int>, maximum: Int = 5, systemImage: String = "star") {
        self.init(
            title: RatingPickerLook.defaultTitle,
            selection: selection,
            maximum: maximum,
            systemImage: systemImage
        )
    }

    /// Creates a rating picker named by a localized string from the app's main bundle, which VoiceOver reads and Voice
    /// Control answers to.
    public init(
        _ titleKey: LocalizedStringKey,
        selection: Binding<Int>,
        maximum: Int = 5,
        systemImage: String = "star"
    ) {
        self.init(title: .given(Text(titleKey)), selection: selection, maximum: maximum, systemImage: systemImage)
    }

    /// Creates a rating picker named by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        selection: Binding<Int>,
        maximum: Int = 5,
        systemImage: String = "star"
    ) {
        self.init(title: .given(Text(titleResource)), selection: selection, maximum: maximum, systemImage: systemImage)
    }

    /// Creates a rating picker named by a string as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        selection: Binding<Int>,
        maximum: Int = 5,
        systemImage: String = "star"
    ) {
        self.init(title: .given(Text(title)), selection: selection, maximum: maximum, systemImage: systemImage)
    }

    /// Creates a rating picker named by a `Text` you have formatted.
    ///
    /// - Parameters:
    ///   - title: What's being rated, which VoiceOver reads and Voice Control answers to; it isn't drawn.
    ///   - selection: The rating, from 0, no rating, to `maximum`.
    ///   - maximum: How many symbols there are; at least 1, 5 by default.
    ///   - systemImage: The SF Symbol each position is drawn as, by its outline's name: a star by default.
    public init(_ title: Text, selection: Binding<Int>, maximum: Int = 5, systemImage: String = "star") {
        self.init(title: .given(title), selection: selection, maximum: maximum, systemImage: systemImage)
    }

    private init(title: ViewAccessibility.Words, selection: Binding<Int>, maximum: Int, systemImage: String) {
        self.title = title
        self.selection = selection
        self.maximum = max(maximum, 1)
        self.systemImage = systemImage
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.layoutDirection) private var layoutDirection
    @EnvironmentLog private var log
    @State private var width: CGFloat = 0
    @State private var touch: PositionTouch?

    /// The rating shown: the selection, kept from 0 to the maximum.
    private var rating: Int {
        RatingPickerLook.clamped(selection.wrappedValue, maximum: maximum)
    }

    /// The picker.
    public var body: some View {
        let tokens = theme.components.ratingPicker
        HStack(spacing: tokens.spacing(in: theme)) {
            ForEach(1...maximum, id: \.self) { position in
                RatingSymbol(
                    fill: position <= rating ? 1 : 0,
                    systemImage: systemImage,
                    tone: tokens.resolvedTone,
                    size: tokens.resolvedSymbolSize
                )
            }
        }
        .opacity(isEnabled ? 1 : theme.opacities.disabled)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .gesture(DragGesture(minimumDistance: 0).onChanged(touched).onEnded(released))
        .steppedByArrowKeys(isEnabled: isEnabled, in: RatingPickerLook.focusShape(in: theme)) { direction in
            step(direction, source: .keyboard)
        }
        .viewAccessibility(accessibility) { (action: RatingPickerLook.Action) in
            switch action {
            case .step(let direction): step(direction, source: .accessibility)
            case .activate: break
            }
        }
        .haptic(.selection, trigger: rating)
        .onChange(of: rating) { _, rating in
            RatingPickerEvents(log: log).changed(to: rating)
        }
    }

    /// What VoiceOver hears of the picker now.
    private var accessibility: ViewAccessibility {
        RatingPickerLook.accessibility(title: title, rating: rating, maximum: maximum)
    }

    /// The position under a touch at `x`, from 1.
    private func position(atX x: CGFloat) -> Int {
        PositionInput.position(atX: x, width: width, count: maximum, layoutDirection: layoutDirection) + 1
    }

    /// A finger went down or moved: the first touch remembers the rating it started from, and a move sets the star
    /// under the finger.
    private func touched(_ value: DragGesture.Value) {
        guard isEnabled else { return }
        var current = touch ?? PositionTouch(startingPosition: rating)
        current.moved(by: value.translation)
        touch = current
        if current.isDrag {
            selection.wrappedValue = position(atX: value.location.x)
        }
    }

    /// The finger lifted: a tap sets the star under it, or clears the rating if it's the star already chosen; a drag
    /// keeps where it ended. Either is written as the person's rating.
    private func released(_ value: DragGesture.Value) {
        defer { touch = nil }
        guard isEnabled, let touch else { return }
        let position = position(atX: value.location.x)
        let start = touch.startingPosition
        let rating = touch.isDrag ? position : RatingPickerLook.ratingAfterTap(on: position, current: start)
        let source: RatingPickerEvents.Source = touch.isDrag ? .drag : .tap
        Self.rate(selection, to: rating, from: start, source: source, events: RatingPickerEvents(log: log))
    }

    /// Moves the rating a star in `direction`, from VoiceOver or the keyboard.
    private func step(_ direction: StepDirection, source: RatingPickerEvents.Source) {
        guard isEnabled else { return }
        let next = PositionInput.stepped(rating, direction, in: 0...maximum)
        Self.rate(selection, to: next, from: rating, source: source, events: RatingPickerEvents(log: log))
    }

    /// What a person's rating does: sets `selection` to `rating` and writes it to `events`, as a rating given or
    /// cleared, when it differs from `previous`, the rating before they acted. A rating that stays the same writes
    /// nothing.
    static func rate(
        _ selection: Binding<Int>,
        to rating: Int,
        from previous: Int,
        source: RatingPickerEvents.Source,
        events: RatingPickerEvents
    ) {
        selection.wrappedValue = rating
        guard rating != previous else { return }
        if rating == 0 {
            events.cleared(source: source)
        } else {
            events.rated(rating, source: source)
        }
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
    /// then "3 of 5" or "No rating"; a swipe moves it, a double tap does nothing, and Voice Control answers to its
    /// title. It takes taps over at least the minimum area.
    static func accessibility(title: ViewAccessibility.Words, rating: Int, maximum: Int) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(title),
            value: value(rating: rating, maximum: maximum),
            activation: ViewAccessibility.ActionValue(Action.activate),
            adjustment: ViewAccessibility.Adjustment(
                increment: Action.step(.increment),
                decrement: Action.step(.decrement)
            ),
            inputLabels: [title],
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// "3 of 5", or "No rating" at 0.
    static func value(rating: Int, maximum: Int) -> ViewAccessibility.Words {
        guard rating > 0 else {
            return .kit(LocalizedStringResource(
                "No rating",
                bundle: #bundle,
                comment: "VoiceOver's value for stars people rate something with, before they've chosen any."
            ))
        }
        return .kit(PositionWords.ofTotal(rating, maximum))
    }
}

/// What a rating picker writes to the log, under "ui.rating-picker": each change of the rating, and each rating a
/// person gives or clears, with how. Never the title or what's being rated.
struct RatingPickerEvents {
    /// How a person gave a rating.
    enum Source: String, CaseIterable {
        /// A tap on a star.
        case tap
        /// A drag across the stars.
        case drag
        /// A swipe in VoiceOver.
        case accessibility
        /// An arrow key.
        case keyboard
    }

    private let log: Log

    /// The category its entries carry.
    static let category = "ui.rating-picker"

    /// Events written to `log`, under the rating picker's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The rating changed to `rating`, by a person or by the app.
    func changed(to rating: Int) {
        log.debug("valueChanged value=\(rating)")
    }

    /// A person gave `rating` stars.
    func rated(_ rating: Int, source: Source) {
        log.info("rated value=\(rating) source=\(name: source)")
    }

    /// A person cleared the rating.
    func cleared(source: Source) {
        log.info("cleared source=\(name: source)")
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
    }
}
