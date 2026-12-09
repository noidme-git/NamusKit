import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Every component that writes to the log, drawn off screen under `.log(_:)` and changed as an app would change it,
/// with its actions run through the seams its views call: each entry at its level, under the component's category,
/// and never with the text the app gave the component. A view that stopped writing an event fails here. Every other
/// component is listed with the reason it writes nothing, and every gallery sample is one or the other.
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
        // The gallery draws every other component too, so only its own entries are compared.
        #expect(sink.entries.filter { $0.category == component.category }.map(Written.init) == expected)
        for entry in sink.entries {
            #expect(!entry.message.contains(Self.appText))
            #expect(Self.hasEntryShape(entry.message), "\(entry.message)")
        }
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

    /// Draws `component` under `log` and changes it, or runs its actions, as an app and a person would, from views
    /// given ``appText`` wherever they take text, and returns the entries it must write, in order.
    static func drive(_ component: LoggingComponent, into log: Log) -> [Written] {
        switch component {
        case .theme: driveTheme(log)
        case .chip: driveChip(log)
        case .iconButton: driveIconButton(log)
        case .field: driveField(log)
        case .banner: driveBanner(log)
        case .emptyState: driveEmptyState(log)
        case .gallery: driveGallery(log)
        case .countdown: driveCountdown(log)
        case .verificationBadge: driveVerificationBadge(log)
        }
    }

    private static func driveTheme(_ log: Log) -> [Written] {
        func themed(_ theme: Theme) -> some View {
            Text(verbatim: appText).theme(theme).log(log)
        }
        let stage = Stage(themed(.glass))
        stage.show(themed(.outlined))
        return [
            Written(.notice, "installed density=regular motion=standard haptics=standard"),
            Written(.notice, "changed density=comfortable motion=calm haptics=standard")
        ]
    }

    private static func driveChip(_ log: Log) -> [Written] {
        func chip(isOn: Bool) -> some View {
            Toggle(isOn: .constant(isOn)) { Text(verbatim: appText) }
                .toggleStyle(.chip)
                .log(log)
        }
        let stage = Stage(chip(isOn: false))
        stage.show(chip(isOn: true))
        stage.show(chip(isOn: false))
        ChipToggle.toggle(.constant(false), events: ChipToggleEvents(log: log))
        return [
            Written(.debug, "changed isOn=true"),
            Written(.debug, "changed isOn=false"),
            Written(.info, "toggled isOn=true")
        ]
    }

    private static func driveIconButton(_ log: Log) -> [Written] {
        let button = IconButton(appText, systemImage: appText, style: .floating(over: .media), role: .destructive) {}
        // Drawing it writes nothing; a tap goes through the seam its action calls.
        _ = Stage(button.log(log))
        button.tap(log: log)
        return [Written(.info, "tapped style=floatingOverMedia role=destructive")]
    }

    private static func driveField(_ log: Log) -> [Written] {
        func field(isFocused: Bool, isInvalid: Bool) -> some View {
            TextField(text: .constant(appText)) { Text(verbatim: appText) }
                .fieldSurface(isFocused: isFocused, isInvalid: isInvalid)
                .log(log)
        }
        let stage = Stage(field(isFocused: false, isInvalid: true))
        stage.show(field(isFocused: false, isInvalid: false))
        stage.show(field(isFocused: true, isInvalid: false))
        stage.show(field(isFocused: true, isInvalid: true))
        stage.show(field(isFocused: false, isInvalid: true))
        return [
            Written(.warning, "invalid"),
            Written(.debug, "valid"),
            Written(.debug, "focusChanged isFocused=true"),
            Written(.warning, "invalid"),
            Written(.debug, "focusChanged isFocused=false")
        ]
    }

    private static func driveBanner(_ log: Log) -> [Written] {
        func banner(tone: Tone, hasMessage: Bool, isPresented: Bool) -> some View {
            Banner(
                appText,
                message: hasMessage ? Text(verbatim: appText) : nil,
                systemImage: appText,
                tone: tone,
                isPresented: .constant(isPresented)
            ) {
                Button(appText) {}
            }
            .log(log)
        }
        let stage = Stage(banner(tone: .warning, hasMessage: true, isPresented: true))
        stage.show(banner(tone: .success, hasMessage: false, isPresented: true))
        BannerCloseButton.close(.constant(true), motion: .standard, events: BannerEvents(log: log))
        stage.show(banner(tone: .success, hasMessage: false, isPresented: false))
        return [
            Written(.notice, "appeared tone=warning message=true actions=true closable=true"),
            Written(.notice, "changed tone=success message=false actions=true closable=true"),
            Written(.info, "closed"),
            Written(.notice, "disappeared")
        ]
    }

    private static func driveEmptyState(_ log: Log) -> [Written] {
        func emptyState(hasDescription: Bool, isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                EmptyState(
                    appText,
                    systemImage: appText,
                    description: hasDescription ? Text(verbatim: appText) : nil
                ) {
                    Button(appText) {}
                }
            }
            .log(log)
        }
        let stage = Stage(emptyState(hasDescription: true, isShown: true))
        stage.show(emptyState(hasDescription: false, isShown: true))
        stage.show(emptyState(hasDescription: false, isShown: false))
        return [
            Written(.notice, "appeared description=true actions=true"),
            Written(.notice, "changed description=false actions=true"),
            Written(.notice, "disappeared")
        ]
    }

    private static func driveGallery(_ log: Log) -> [Written] {
        func gallery(isShown: Bool) -> some View {
            Shown(isShown: isShown) { ComponentGallery() }.log(log)
        }
        let stage = Stage(gallery(isShown: true))
        stage.show(gallery(isShown: false))
        return [
            Written(.notice, "appeared samples=\(ComponentSample.allCases.count)"),
            Written(.notice, "disappeared")
        ]
    }

    private static func driveCountdown(_ log: Log) -> [Written] {
        func countdown(until end: Date) -> some View {
            CountdownText(until: end, endedText: Text(verbatim: appText)).log(log)
        }
        // Hours either side of each phase's edge, so the clock that passes while the test draws never moves one.
        let now = Date.now
        let stage = Stage(countdown(until: now.addingTimeInterval(3 * 60 * 60)))
        stage.show(countdown(until: now.addingTimeInterval(30 * 60)))
        stage.show(countdown(until: now.addingTimeInterval(-60 * 60)))
        return [
            Written(.debug, "appeared phase=running"),
            Written(.debug, "phaseChanged phase=endingSoon"),
            Written(.debug, "phaseChanged phase=ended")
        ]
    }

    private static func driveVerificationBadge(_ log: Log) -> [Written] {
        let custom = VerificationKind.custom(id: appText, title: Text(verbatim: appText), systemImage: appText)
        let badge = VerificationBadge(custom, showsCaption: true) {}
        // Drawing it writes nothing; a tap goes through the seam its action calls.
        _ = Stage(badge.log(log))
        VerificationBadge(.photo) {}.explain(log: log)
        badge.explain(log: log)
        return [
            Written(.info, "explainTapped kind=photo"),
            Written(.info, "explainTapped kind=custom id=<redacted>")
        ]
    }
}

extension LogCoverageTests {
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
        case textRole
        case icon
        case separator
        case priceText
        case originalPriceText
        case countText
        case timestampText
        case stockStatusText
        case matchHighlightText
        case ratingSymbol
        case indicatorDot
        case selectionMark
        case stepMarker
        case stepConnector
        case swipeStamp
        case imagePlaceholder
        case skeleton
        case cardSurfaceButtonStyle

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
            case .textRole:
                "textRole(_:) only sets a font and a colour from the theme."
            case .icon:
                "Icon only draws the symbol it's given; nothing in it can be tapped or changes by itself."
            case .separator:
                "Separator only draws a line."
            case .priceText:
                "PriceText only formats the price it's given; an amount is never logged, and the app writes the change."
            case .originalPriceText:
                "OriginalPriceText only formats the price it's given; an amount is never logged."
            case .countText:
                "CountText only formats the count it's given; the app writes the change that sets it."
            case .timestampText:
                "TimestampText only formats the date it's given; its minutely update is a tick, not an event."
            case .stockStatusText:
                "StockStatusText only words the status it's given; the app writes the change that sets it."
            case .matchHighlightText:
                "MatchHighlightText only draws a suggestion; it never logs the suggestion or what was typed."
            case .ratingSymbol:
                "RatingSymbol only draws the share it's given; the rating view around it writes what people rate."
            case .indicatorDot:
                "IndicatorDot only draws whether it's active; the view it marks, such as a page indicator, writes the "
                    + "change."
            case .selectionMark:
                "SelectionMark only draws whether its choice is selected; the row people tap writes the choice."
            case .stepMarker:
                "StepMarker only draws its step's status; the view that lays the steps out writes the change of step."
            case .stepConnector:
                "StepConnector only draws the line to a step; the markers and their view carry the steps."
            case .swipeStamp:
                "SwipeStamp only follows the drag progress it's given; the card that owns the drag writes the swipe."
            case .imagePlaceholder:
                "ImagePlaceholder only draws why there's no image; the view that loads the image writes its loads "
                    + "and failures."
            case .skeleton:
                "SkeletonBlock and skeleton(_:) only draw placeholders; the view that loads the content writes its "
                    + "loads."
            case .cardSurfaceButtonStyle:
                "CardSurfaceButtonStyle only draws a card that's a button; the card's action writes what it does."
            }
        }
    }

    /// What `sample` writes, through which component: a switch over every sample of every group, so none can be
    /// added without saying what it writes.
    static func duty(of sample: ComponentSample) -> Duty {
        switch sample {
        case .base(let sample): baseDuty(of: sample)
        case .text(let sample): textDuty(of: sample)
        case .mark(let sample): markDuty(of: sample)
        }
    }

    /// What one of the base components' samples writes, as ``duty(of:)`` asks.
    static func baseDuty(of sample: BaseSample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .avatar, .avatarSymbol, .avatarWithoutName:
            .silent(.avatar)
        case .badgeCount, .badgeOverflow, .badgeLabel, .badgeMuted, .badgeDiscount:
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

/// Draws a view off screen, then draws it again each time its content changes, as one view: each drawing runs the
/// view's `onAppear`, `onChange` and `onDisappear`, as a screen's updates would.
@MainActor
private final class Stage<Content: View> {
    private let renderer: ImageRenderer<Content>

    /// Draws `content`.
    init(_ content: Content) {
        renderer = ImageRenderer(content: content)
        draw()
    }

    /// Draws `content` in place of what was drawn.
    func show(_ content: Content) {
        renderer.content = content
        draw()
    }

    private func draw() {
        _ = renderer.cgImage
    }
}

/// `content` while `isShown`, else nothing: what an app does to hide a view.
private struct Shown<Content: View>: View {
    let isShown: Bool
    @ViewBuilder let content: Content

    var body: some View {
        if isShown {
            content
        }
    }
}
