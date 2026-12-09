import NamusKitCore
import SwiftUI

extension View {
    /// Gives the kit's views below a log to write to: what people do with them, what they show, and what fails.
    ///
    /// Until an app gives one, the views write nothing and build no messages. Give the log once, at the root of each
    /// scene, outside `.theme(_:)` so the theme's own entries are written too:
    ///
    /// ```swift
    /// WindowGroup {
    ///     ContentView()
    ///         .theme(theme)
    ///         .log(log)
    /// }
    /// ```
    ///
    /// Each view writes on a copy of `log` under a category of its own, such as "ui.banner", at the levels `Log`
    /// describes, and never writes the words, symbols or other text the app gave it. Apply the modifier again where a
    /// part of the app writes to another log, such as one with a lower minimum level. See <doc:Logging>.
    public func log(_ log: Log) -> some View {
        modifier(LogModifier(log: log))
    }
}

/// Hands a log down to the views below, behind one reference for the life of the modifier.
///
/// Its `body` puts the newest log in the reference: the kit's one write during a view update, and a sanctioned one.
/// `Log` can't be compared, since it holds its clock as a closure, so no `onChange` can see a new log arrive, and
/// the write is a single store into a reference that only actions, `onChange`, `onAppear` and `onDisappear` read
/// later: it changes nothing a view draws and logs nothing. `@State` makes a throwaway reference each time the
/// modifier is made; SwiftUI keeps the first, and the rest are a small allocation each.
private struct LogModifier: ViewModifier {
    let log: Log

    @State private var reference = LogReference()

    func body(content: Content) -> some View {
        // The views read the log only when something happens, so a new log is put in the same reference rather than
        // handed down as a new value: nothing below draws again for it.
        reference.log = log
        return content.environment(\.logReference, reference)
    }
}

/// The log a `.log(_:)` hands down, kept behind a reference.
///
/// A `Log` holds its clock as a closure, and the environment can't compare closures, so a log handed down as a value
/// would count as changed at every update above a view and draw again every view that reads it. The environment
/// compares a reference by its identity instead, and this one stays the same for the life of its modifier.
@MainActor
final class LogReference {
    /// The log the views below write to.
    var log: Log

    /// A reference to `log`.
    init(_ log: Log = .disabled) {
        self.log = log
    }
}

extension EnvironmentValues {
    /// The log handed down by the nearest `.log(_:)`, or nil where there's none.
    @Entry var logReference: LogReference?
}

/// The log the kit's views and modifiers write to: the one `.log(_:)` handed down, or `Log.disabled` where none did.
///
/// Read it in actions and in `onChange`, `task`, `onAppear` and `onDisappear`, never in `body`, and write through a
/// component's own events, which give it the component's category:
///
/// ```swift
/// @EnvironmentLog private var log
///
/// Button { BannerEvents(log: log).closed() } label: { … }
/// ```
@propertyWrapper
struct EnvironmentLog: DynamicProperty {
    @Environment(\.logReference) private var reference

    /// Reads the log from the environment.
    init() {}

    /// The log handed down, or `Log.disabled`.
    @MainActor var wrappedValue: Log {
        Self.log(from: reference)
    }

    /// The log `reference` holds, or `Log.disabled` without one.
    @MainActor static func log(from reference: LogReference?) -> Log {
        reference?.log ?? .disabled
    }
}

/// The kit's views and modifiers that write to the log, each under a category of its own.
///
/// Every case has its events next to the code that writes them, such as ``BannerEvents``, and the log-coverage tests
/// draw each one under a log and change it, so a view that stops writing an event fails them. Views that only draw
/// what they're given write nothing; the tests list them with the reason.
enum LoggingComponent: String, CaseIterable, Sendable {
    /// `.theme(_:)`: a theme installed or changed.
    case theme
    /// ``ChipToggleStyle``: a chip turned on or off.
    case chip
    /// ``IconButton``: a tap.
    case iconButton = "icon-button"
    /// `.fieldSurface(isFocused:isInvalid:)`: focus and validity.
    case field
    /// ``Banner``: shown, changed, closed.
    case banner
    /// ``EmptyState``: shown and changed.
    case emptyState = "empty-state"
    /// The component gallery page: shown.
    case gallery
    /// ``CountdownText``: its phase as it appears, and each change of phase.
    case countdown
    /// ``VerificationBadge``: a tap to explain what was checked.
    case verificationBadge = "verification-badge"
    /// `concealed(_:label:)`: content hidden and shown.
    case concealed
    /// ``SymbolToggleStyle``: a symbol turned on or off.
    case symbolToggle = "symbol-toggle"
    /// ``Swatch``: a pattern's image loaded, failed, or with no loader to load it.
    case swatch
    /// ``SelectionMarkToggleStyle``: a checkbox turned on or off.
    case selectionMarkToggle = "selection-mark-toggle"

    /// The category its entries carry: "ui." and its name, such as "ui.icon-button".
    var category: String {
        "ui.\(rawValue)"
    }
}

extension Log {
    /// A copy that writes under `component`'s category.
    func component(_ component: LoggingComponent) -> Log {
        var log = self
        log.category = component.category
        return log
    }
}

extension LogMessage.StringInterpolation {
    /// Appends the name of a case of one of the kit's own enumerations, such as a tone or a density: a word the kit
    /// defines, never one the app passed in.
    mutating func appendInterpolation(name value: some CaseIterable) {
        appendInterpolation(public: String(describing: value))
    }
}
