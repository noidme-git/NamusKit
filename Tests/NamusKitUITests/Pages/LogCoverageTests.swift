import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Every component that writes to the log, driven through each of its events without a view: each entry at its level,
/// under the component's category, and never with the text the app gave the component. Every other component is
/// listed with the reason it writes nothing, and every gallery sample is one or the other.
@MainActor
struct LogCoverageTests {
    /// Words the components below are given as their titles, messages, descriptions and symbols. No entry may carry
    /// them.
    nonisolated static let appText = "Kq3 Private Words"

    /// Whether `message` has the shape every entry has: an event's name, then fields whose values are the kit's own
    /// words, Booleans, counts or redacted identifiers. Free text, such as a title, doesn't fit.
    static func hasEntryShape(_ message: String) -> Bool {
        message.wholeMatch(of: #/[a-z][A-Za-z]*( [a-z][A-Za-z]*=([a-z][A-Za-z]*|[0-9]+|<id:[0-9a-f]{6}>|<redacted>))*/#)
            != nil
    }

    @Test(
        "Each event is written at its level, under its component's category, with no text the app gave",
        arguments: LoggingComponent.allCases
    )
    func eachEvent(component: LoggingComponent) {
        let sink = InMemoryLogSink()
        let expected = Self.drive(component, into: Log(category: "app", sink: sink, minimumLevel: .debug))
        #expect(sink.entries.map(Written.init) == expected)
        for entry in sink.entries {
            #expect(entry.category == component.category)
            #expect(!entry.message.contains(Self.appText))
            #expect(Self.hasEntryShape(entry.message), "\(entry.message)")
        }
    }

    @Test("With Log.disabled, every event runs and nothing is written", arguments: LoggingComponent.allCases)
    func disabledWritesNothing(component: LoggingComponent) {
        let builder = MessageBuilder()
        let log = Log.disabled.component(component)
        for level in LogLevel.allCases {
            log.write(builder.message(), at: level)
        }
        #expect(builder.count == 0)
        // Every event goes through the log it's given, so driving them all with the disabled log writes nowhere.
        _ = Self.drive(component, into: .disabled)
    }

    @Test("Every sample in the gallery either writes through a covered component or is listed as silent, with a reason")
    func everySampleIsAccountedFor() {
        let duties = ComponentSample.allCases.map(Self.duty)
        var writers = Set<LoggingComponent>()
        var silent = Set<SilentComponent>()
        for duty in duties {
            switch duty {
            case .writes(let component): writers.insert(component)
            case .silent(let component): silent.insert(component)
            }
        }
        // The theme wraps every sample and the gallery is the page itself: neither is a sample of its own.
        writers.formUnion([.theme, .gallery])
        #expect(writers == Set(LoggingComponent.allCases))
        #expect(silent == Set(SilentComponent.allCases))
        for component in SilentComponent.allCases {
            #expect(!component.reason.isEmpty, "\(component)")
        }
    }

    // MARK: - Driving each component

    /// One entry as a test expects it.
    struct Written: Equatable, CustomStringConvertible {
        let level: LogLevel
        let message: String

        init(_ level: LogLevel, _ message: String) {
            self.level = level
            self.message = message
        }

        init(_ entry: LogEntry) {
            self.init(entry.level, entry.message)
        }

        var description: String {
            "\(level) \(message)"
        }
    }

    /// Drives every event of `component` into `log`, from components given ``appText`` wherever they take text, and
    /// returns the entries each must write, in order.
    static func drive(_ component: LoggingComponent, into log: Log) -> [Written] {
        switch component {
        case .theme: driveTheme(log)
        case .chip: driveChip(log)
        case .iconButton: driveIconButton(log)
        case .field: driveField(log)
        case .banner: driveBanner(log)
        case .emptyState: driveEmptyState(log)
        case .gallery: driveGallery(log)
        }
    }

    private static func driveTheme(_ log: Log) -> [Written] {
        let events = ThemeEvents(log: log)
        events.installed(.glass)
        events.changed(to: .outlined)
        return [
            Written(.notice, "installed density=regular motion=standard haptics=standard"),
            Written(.notice, "changed density=comfortable motion=calm haptics=standard")
        ]
    }

    private static func driveChip(_ log: Log) -> [Written] {
        let events = ChipToggleEvents(log: log)
        events.toggled(isOn: true)
        events.changed(isOn: true)
        events.changed(isOn: false)
        return [
            Written(.info, "toggled isOn=true"),
            Written(.debug, "changed isOn=true"),
            Written(.debug, "changed isOn=false")
        ]
    }

    private static func driveIconButton(_ log: Log) -> [Written] {
        IconButton(appText, systemImage: appText, style: .floating(over: .media), role: .destructive) {}
            .tap(log: log)
        return [Written(.info, "tapped style=floatingOverMedia role=destructive")]
    }

    private static func driveField(_ log: Log) -> [Written] {
        let events = FieldEvents(log: log)
        events.focusChanged(isFocused: true)
        events.validityChanged(from: false, to: true)
        events.validityChanged(from: true, to: false)
        events.focusChanged(isFocused: false)
        return [
            Written(.debug, "focusChanged isFocused=true"),
            Written(.warning, "invalid"),
            Written(.debug, "valid"),
            Written(.debug, "focusChanged isFocused=false")
        ]
    }

    private static func driveBanner(_ log: Log) -> [Written] {
        let events = BannerEvents(log: log)
        let full = Banner(
            appText,
            message: Text(verbatim: appText),
            systemImage: appText,
            tone: .warning,
            isPresented: .constant(true)
        ) {
            Button(appText) {}
        }
        events.appeared(full.summary)
        events.changed(Banner(appText, systemImage: appText, tone: .success).summary)
        BannerCloseButton.close(.constant(true), motion: .standard, events: events)
        events.disappeared()
        return [
            Written(.notice, "appeared tone=warning message=true actions=true closable=true"),
            Written(.notice, "changed tone=success message=false actions=false closable=false"),
            Written(.info, "closed"),
            Written(.notice, "disappeared")
        ]
    }

    private static func driveEmptyState(_ log: Log) -> [Written] {
        let events = EmptyStateEvents(log: log)
        let full = EmptyState(appText, systemImage: appText, description: Text(verbatim: appText)) {
            Button(appText) {}
        }
        events.appeared(full.summary)
        events.changed(EmptyState(appText, systemImage: appText).summary)
        events.disappeared()
        return [
            Written(.notice, "appeared description=true actions=true"),
            Written(.notice, "changed description=false actions=false"),
            Written(.notice, "disappeared")
        ]
    }

    private static func driveGallery(_ log: Log) -> [Written] {
        let events = GalleryEvents(log: log)
        events.appeared(sampleCount: ComponentSample.allCases.count)
        events.disappeared()
        return [
            Written(.notice, "appeared samples=\(ComponentSample.allCases.count)"),
            Written(.notice, "disappeared")
        ]
    }

    // MARK: - What each sample writes

    /// Whether a sample's component writes to the log.
    enum Duty {
        /// It writes as this component.
        case writes(LoggingComponent)
        /// It writes nothing, for the component's reason.
        case silent(SilentComponent)
    }

    /// The components that write nothing, and why.
    enum SilentComponent: String, CaseIterable {
        case avatar
        case badge
        case chip
        case buttonStyles
        case listRow
        case surface
        case textStyle
        case motion
        case haptic

        /// Why it writes nothing.
        var reason: String {
            switch self {
            case .avatar:
                "Avatar only draws the picture and name it's given; nothing in it can be tapped or changes by itself."
            case .badge:
                "Badge only draws the count or label it's given; the app writes the change that sets it."
            case .chip:
                "Chip only draws its title; a chip people toggle is ChipToggleStyle, which writes under ui.chip."
            case .buttonStyles:
                "PrimaryButtonStyle, SecondaryButtonStyle and FloatingButtonStyle only draw a button; the action the "
                    + "app or the owning component gives the button writes the tap."
            case .listRow:
                "ListRow is one element with no control of its own; the control around it writes."
            case .surface:
                "surface(_:) only draws a role's material; the theme that decides it writes when it's installed."
            case .textStyle:
                "textStyle(_:) only sets a font from the theme."
            case .motion:
                "motion(_:value:) and motionTransition(_:) only time changes the view's owner makes and writes."
            case .haptic:
                "haptic(_:trigger:) answers a change the control that owns it writes; whether haptics play is the "
                    + "theme's, written when it's installed."
            }
        }
    }

    /// What `sample` writes, through which component: a switch over every sample, so none can be added without
    /// saying what it writes.
    static func duty(of sample: ComponentSample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .avatar, .avatarSymbol, .avatarWithoutName:
            .silent(.avatar)
        case .badgeCount, .badgeOverflow, .badgeLabel, .badgeMuted:
            .silent(.badge)
        case .chip, .chipSelected:
            .silent(.chip)
        case .chipToggle:
            .writes(.chip)
        case .primaryButton, .destructivePrimaryButton, .secondaryButton, .floatingButton, .floatingButtonOverMedia:
            .silent(.buttonStyles)
        case .iconButtonBorderless, .iconButtonPrimary, .iconButtonSecondaryDestructive, .iconButtonFloating,
             .iconButtonFloatingDisabled, .iconButtonOverMedia:
            .writes(.iconButton)
        case .listRow, .listRowPlain:
            .silent(.listRow)
        case .banner, .bannerPlain:
            .writes(.banner)
        case .emptyState:
            .writes(.emptyState)
        case .field, .fieldFocused, .fieldInvalid:
            .writes(.field)
        case .surfaceBackground, .surfaceCard, .surfaceField, .surfaceChip, .surfaceBar, .surfaceFloatingControl,
             .surfaceSheet, .surfaceMenu, .surfaceOverlayOnMedia, .surfaceInShape:
            .silent(.surface)
        case .textStyle:
            .silent(.textStyle)
        case .motion:
            .silent(.motion)
        case .haptic:
            .silent(.haptic)
        }
    }
}
