import NamusKitCore
import SwiftUI

/// The place an app works with, such as where an order is sent, on a line a person taps to choose another: "Deliver
/// to Asha, Bengaluru 560001".
///
/// ```swift
/// LocationLine("Deliver to \(address.name), \(address.city) \(address.postalCode)") { showPicker() }
/// LocationLine("Add a delivery address", status: .notSet) { showPicker() }
/// LocationLine("Finding where you are", status: .detecting) { showPicker() }
/// ```
///
/// The app's words name the place, and say what its status means: a pin leads them, and a chevron follows, as the
/// line opens the app's picker wherever it's tapped. A place not set yet is asked for in the accent; while the app
/// finds where the person is, a spinner takes the pin's place; a place nothing goes to is drawn in warning, with a
/// warning symbol in place of the pin, so it shows by its shape as well as its colour. The words take two lines, and as
/// many as they need at accessibility text sizes; the line mirrors right to left.
///
/// VoiceOver reads one button, named by the app's words, which Voice Control answers to; "In progress" follows them
/// while the app finds the place. Hardware keyboards and Full Keyboard Access reach it, and it takes taps over at least
/// ``HitArea/minimumSize``.
///
/// It writes to the log under "ui.location-line", at info, each tap, with the status the line showed; never the place
/// or the app's words.
///
/// Don't use it for a list of places to choose from: that's ``PlaceRow``.
///
/// - Made of: an ``Icon`` or a spinner, the app's words in a text look, and an ``Icon`` chevron, in a button with no
///   chrome of its own.
/// - Used by: an app's headers and checkout, where people set where things go.
public struct LocationLine: View {
    /// What the line knows of the place.
    public enum Status: Sendable, Hashable, CaseIterable {
        /// A place is set, and the app's words name it.
        case set
        /// No place is set yet: the app's words ask for one, in the accent.
        case notSet
        /// The app is finding where the person is: its words, with a spinner.
        case detecting
        /// A place is set, but nothing goes there: the app's words say so, in warning, with a warning symbol.
        case notServiceable
    }

    private let title: Text
    private let status: Status
    private let action: () -> Void

    /// Creates a location line from a localized string in the app's main bundle.
    public init(_ titleKey: LocalizedStringKey, status: Status = .set, action: @escaping () -> Void) {
        self.init(Text(titleKey), status: status, action: action)
    }

    /// Creates a location line from a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(_ titleResource: LocalizedStringResource, status: Status = .set, action: @escaping () -> Void) {
        self.init(Text(titleResource), status: status, action: action)
    }

    /// Creates a location line from a string shown as it is, such as an address the person typed.
    @_disfavoredOverload
    public init<Title: StringProtocol>(_ title: Title, status: Status = .set, action: @escaping () -> Void) {
        self.init(Text(title), status: status, action: action)
    }

    /// Creates a location line from a `Text` you have formatted.
    ///
    /// - Parameters:
    ///   - title: The app's words for the place, or for asking for one.
    ///   - status: What the line knows of the place; set by default.
    ///   - action: What a tap does, such as showing the app's own way to choose a place.
    public init(_ title: Text, status: Status = .set, action: @escaping () -> Void) {
        self.title = title
        self.status = status
        self.action = action
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.dynamicTypeSize) private var textSize
    @EnvironmentLog private var log

    /// The line.
    public var body: some View {
        Button {
            Self.tap(status, events: LocationLineEvents(log: log), action: action)
        } label: {
            HStack(spacing: theme.spacing.xSmall) {
                mark
                title
                    .textLook(LocationLineLook.text(status))
                    .lineLimit(textSize.isAccessibilitySize ? nil : LocationLineLook.lineLimit)
                    .fixedSize(horizontal: false, vertical: true)
                    .textMarkRoom(.vertical)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Icon(systemImage: LocationLineLook.chevron, textStyle: LocationLineLook.textStyle)
            }
            .contentShape(.rect)
        }
        .buttonStyle(MarkButtonStyle(focusShape: .roundedRectangle(radius: theme.corners.small)))
        .viewAccessibility(LocationLineLook.accessibility(status))
    }

    /// The pin, the warning symbol or the spinner before the words.
    @ViewBuilder private var mark: some View {
        switch LocationLineLook.mark(status) {
        case .symbol(let systemImage, let coloring):
            Icon(systemImage: systemImage, coloring: coloring, textStyle: LocationLineLook.textStyle)
        case .spinner:
            ProgressView()
                .controlSize(.small)
                .viewAccessibility(.hidden)
        }
    }

    /// What a tap does: writes the status the line showed, then runs the app's `action`.
    static func tap(_ status: Status, events: LocationLineEvents, action: () -> Void) {
        events.tapped(status)
        action()
    }
}

/// How a location line looks and reads in each status: pure value code, which writes nothing to the log.
enum LocationLineLook {
    /// What leads the words.
    enum Mark: Hashable {
        /// A symbol, in a colour.
        case symbol(String, Icon.Coloring)
        /// A spinner, while the app finds the place.
        case spinner
    }

    /// The text style the words and their marks are sized by: a line under a header, smaller than the body.
    static let textStyle = Font.TextStyle.subheadline
    /// How many lines the words take below the accessibility text sizes.
    static let lineLimit = 2
    /// The chevron after the words, which turns to face the other way right to left.
    static let chevron = "chevron.forward"

    /// The words' look: the body's weight at ``textStyle``, in the accent to ask for a place, in warning where
    /// nothing goes, else in the main text colour.
    static func text(_ status: LocationLine.Status) -> TextLook {
        let coloring: TextLook.Coloring = switch status {
        case .set, .detecting: .primary
        case .notSet: .tone(.accent)
        case .notServiceable: .tone(.warning)
        }
        return TextLook(.body, textStyle: textStyle, coloring: coloring)
    }

    /// What leads the words: a pin, in the accent while asking for a place; a warning symbol where nothing goes; a
    /// spinner while the app finds the place.
    static func mark(_ status: LocationLine.Status) -> Mark {
        switch status {
        case .set: .symbol("mappin.and.ellipse", .neutral)
        case .notSet: .symbol("mappin.and.ellipse", .tone(.accent))
        case .detecting: .spinner
        case .notServiceable: .symbol("exclamationmark.triangle.fill", .tone(.warning))
        }
    }

    /// What VoiceOver hears of the line: the button by the app's words, as the system reads it, "In progress" after
    /// them while the app finds the place; and taps over the minimum area.
    static func accessibility(_ status: LocationLine.Status) -> ViewAccessibility {
        ViewAccessibility(
            value: status == .detecting ? InProgressAnnouncement.value : nil,
            minimumHitSide: HitArea.minimumSize
        )
    }
}

/// What a location line writes to the log, under "ui.location-line": each tap, with the status it showed. Never the
/// place or the app's words.
struct LocationLineEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.location-line"

    /// Events written to `log`, under the location line's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the line while it showed `status`.
    func tapped(_ status: LocationLine.Status) {
        log.info("tapped status=\(public: Self.name(of: status))")
    }

    /// The status's name in the log.
    static func name(of status: LocationLine.Status) -> String {
        switch status {
        case .set: "set"
        case .notSet: "notSet"
        case .detecting: "detecting"
        case .notServiceable: "notServiceable"
        }
    }
}

#Preview("Location line") {
    ThemesPreview {
        VStack(alignment: .leading) {
            LocationLine(String("Deliver to Asha, Bengaluru 560001")) {}
            LocationLine(String("Add a delivery address"), status: .notSet) {}
            LocationLine(String("Finding where you are"), status: .detecting) {}
            LocationLine(String("Nothing is delivered to 744101 yet"), status: .notServiceable) {}
        }
        .frame(width: 300)
    }
}
