import NamusKitCore
import SwiftUI

/// A symbol with its word under it, as one button: a contact's actions (Audio, Video, Search), an attach sheet's items,
/// a call's controls (Mute, Speaker, Video), a shop's promises ("7-day return"), a timed boost.
///
/// ```swift
/// ActionTile("Audio", systemImage: "phone.fill") {
///     call(contact)
/// }
///
/// ActionTile("Mute", systemImage: "mic.slash.fill", isOn: $isMuted)
/// ```
///
/// - States: in a circle, in a square with the theme's medium corners, as tiles have, or plain, the symbol alone; a
///   toggle off, on the theme's floating control surface, or on, filled in the tokens' tone, which differs by fill as
///   well as colour; with a count, as a ``Badge``; with a ring that fills with a task's progress; disabled, as
///   `.disabled(true)` makes it, in the theme's disabled opacity. The symbol's shape grows with Dynamic Type, up to
///   twice its size, and the word wraps under it.
/// - Interactions: a tap runs `action`, or flips `isOn`, with the theme's selection haptic.
///
/// VoiceOver reads it as a button named by its word, or as a toggle, selected while it's on, then the count or how far
/// the task has gone; Voice Control answers to the word. It shows the theme's focus ring and takes taps over at least
/// ``HitArea/minimumSize``. It writes to the log under "ui.action-tile", at info, each tap, and each toggle with the
/// value it turns to, and at debug each change to a toggle, by a person or by the app: never its word. The screen
/// around it writes which action it was.
///
/// Don't use it for a list's actions, which are rows, or for a symbol without a word: that's an ``IconButton``.
///
/// - Made of: an ``Icon`` on the theme's floating control surface or a tone's fill, a word in the caption text role, a
///   ``Badge``, a progress view in ``RingProgressViewStyle``, and ``TextMarkRoom`` around the word.
/// - Used by: an app's contact pages, attach sheets, call controls and product pages.
public struct ActionTile: View {
    /// What the symbol sits on.
    public enum Style: Sendable, Hashable, CaseIterable {
        /// A circle: a call's controls, a contact's actions.
        case circle
        /// A square with the theme's medium corners, as tiles have: an attach sheet's items.
        case square
        /// The symbol alone, in the accent: a shop's promises.
        case plain
    }

    /// What a tap does: an action, or flipping a value.
    private enum Kind {
        case action(() -> Void)
        case toggle(Binding<Bool>)

        /// Whether the tile turns something on and off.
        var isToggle: Bool {
            if case .toggle = self { true } else { false }
        }
    }

    private let title: Text
    private let systemImage: String
    private let style: Style
    private let kind: Kind
    private let badgeCount: Int
    private let progress: Double?

    /// Creates an action tile that runs an action.
    ///
    /// - Parameters:
    ///   - titleKey: Its word, looked up in the app's strings.
    ///   - systemImage: The SF Symbol over the word.
    ///   - style: What the symbol sits on: a circle by default.
    ///   - badgeCount: A count shown on the symbol, such as unread items; 0, the default, shows none.
    ///   - progress: How far a task has gone, from 0 to 1, shown as a ring; nil, the default, shows none.
    ///   - action: What a tap does.
    public init(
        _ titleKey: LocalizedStringKey,
        systemImage: String,
        style: Style = .circle,
        badgeCount: Int = 0,
        progress: Double? = nil,
        action: @escaping () -> Void
    ) {
        self.init(
            Text(titleKey),
            systemImage: systemImage,
            style: style,
            badgeCount: badgeCount,
            progress: progress,
            action: action
        )
    }

    /// Creates an action tile that runs an action, named by a localized string resource, such as one from a package's
    /// own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        systemImage: String,
        style: Style = .circle,
        badgeCount: Int = 0,
        progress: Double? = nil,
        action: @escaping () -> Void
    ) {
        self.init(
            Text(titleResource),
            systemImage: systemImage,
            style: style,
            badgeCount: badgeCount,
            progress: progress,
            action: action
        )
    }

    /// Creates an action tile that runs an action, named by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        systemImage: String,
        style: Style = .circle,
        badgeCount: Int = 0,
        progress: Double? = nil,
        action: @escaping () -> Void
    ) {
        self.init(
            Text(title),
            systemImage: systemImage,
            style: style,
            badgeCount: badgeCount,
            progress: progress,
            action: action
        )
    }

    /// Creates an action tile that runs an action, named by a `Text`, such as a formatted one.
    ///
    /// - Parameters:
    ///   - title: Its word.
    ///   - systemImage: The SF Symbol over the word.
    ///   - style: What the symbol sits on: a circle by default.
    ///   - badgeCount: A count shown on the symbol; 0, the default, shows none.
    ///   - progress: How far a task has gone, from 0 to 1, shown as a ring; nil, the default, shows none.
    ///   - action: What a tap does.
    public init(
        _ title: Text,
        systemImage: String,
        style: Style = .circle,
        badgeCount: Int = 0,
        progress: Double? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.style = style
        kind = .action(action)
        self.badgeCount = badgeCount
        self.progress = progress
    }

    /// Creates an action tile that turns something on and off, such as a call's microphone.
    ///
    /// - Parameters:
    ///   - titleKey: Its word, looked up in the app's strings.
    ///   - systemImage: The SF Symbol over the word.
    ///   - isOn: Whether it's on.
    ///   - style: What the symbol sits on: a circle by default.
    public init(_ titleKey: LocalizedStringKey, systemImage: String, isOn: Binding<Bool>, style: Style = .circle) {
        self.init(Text(titleKey), systemImage: systemImage, isOn: isOn, style: style)
    }

    /// Creates an action tile that turns something on and off, named by a localized string resource, such as one from a
    /// package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        systemImage: String,
        isOn: Binding<Bool>,
        style: Style = .circle
    ) {
        self.init(Text(titleResource), systemImage: systemImage, isOn: isOn, style: style)
    }

    /// Creates an action tile that turns something on and off, named by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        systemImage: String,
        isOn: Binding<Bool>,
        style: Style = .circle
    ) {
        self.init(Text(title), systemImage: systemImage, isOn: isOn, style: style)
    }

    /// Creates an action tile that turns something on and off, named by a `Text`.
    ///
    /// - Parameters:
    ///   - title: Its word.
    ///   - systemImage: The SF Symbol over the word.
    ///   - isOn: Whether it's on.
    ///   - style: What the symbol sits on: a circle by default.
    public init(_ title: Text, systemImage: String, isOn: Binding<Bool>, style: Style = .circle) {
        self.title = title
        self.systemImage = systemImage
        self.style = style
        kind = .toggle(isOn)
        badgeCount = 0
        progress = nil
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The tile.
    public var body: some View {
        let isOn = if case .toggle(let isOn) = kind { isOn.wrappedValue } else { false }
        Button {
            switch kind {
            case .action(let action): Self.tap(events: ActionTileEvents(log: log), action: action)
            case .toggle(let isOn): ToggleEvents(log: log, category: ActionTileEvents.category).toggle(isOn)
            }
        } label: {
            ActionTileFace(
                title: title,
                systemImage: systemImage,
                style: style,
                isOn: isOn,
                badgeCount: badgeCount,
                progress: progress
            )
        }
        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
        .viewAccessibility(ActionTileLook.accessibility(
            isToggle: kind.isToggle,
            isOn: isOn,
            badgeCount: badgeCount,
            progress: progress
        ))
        .haptic(.selection, trigger: isOn)
        .onChange(of: isOn) { _, isOn in
            ToggleEvents(log: log, category: ActionTileEvents.category).changed(isOn: isOn)
        }
    }

    /// What a tap on an action tile does: writes it, then runs `action`.
    static func tap(events: ActionTileEvents, action: () -> Void) {
        events.tapped()
        action()
    }
}

/// A tile's symbol on its shape, with its count and ring, and its word under it.
private struct ActionTileFace: View {
    let title: Text
    let systemImage: String
    let style: ActionTile.Style
    let isOn: Bool
    let badgeCount: Int
    let progress: Double?

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @TextScale(relativeTo: .body) private var textScale

    var body: some View {
        let tokens = theme.components.actionTile
        let side = ActionTileLook.growth.scaled(tokens.diameter(in: theme), textScale: textScale)
        VStack(spacing: tokens.spacing(in: theme)) {
            ActionTileGlyph(
                systemImage: systemImage,
                style: style,
                isOn: isOn,
                onTone: tokens.resolvedOnTone,
                side: side
            )
            .overlay {
                if let progress {
                    ProgressView(value: min(max(progress, 0), 1))
                        .progressViewStyle(.ring(tone: tokens.resolvedOnTone))
                        .viewAccessibility(.hidden)
                }
            }
            .overlay(alignment: .topTrailing) {
                if badgeCount > 0 {
                    Badge(count: badgeCount)
                        .viewAccessibility(.hidden)
                }
            }
            title
                .textRole(.caption)
                .multilineTextAlignment(.center)
                .lineLimit(theme.labelLineLimit)
                // Its marks pass the symbol above it and the tile's other edges.
                .textMarkRoom()
        }
        .opacity(isEnabled ? 1 : theme.opacities.disabled)
    }
}

/// The symbol on its shape: the floating control surface while off, the tone's fill while on, or the symbol alone.
private struct ActionTileGlyph: View {
    let systemImage: String
    let style: ActionTile.Style
    let isOn: Bool
    let onTone: Tone
    let side: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let shape = ActionTileLook.shape(style, in: theme)
        switch (style, isOn) {
        case (.plain, _):
            Icon(systemImage: systemImage, coloring: .tone(onTone), textStyle: .title2)
                .symbolVariant(isOn ? .fill : .none)
                .frame(minWidth: HitArea.minimumSize, minHeight: HitArea.minimumSize)
        case (_, false):
            Icon(systemImage: systemImage, coloring: .accent, textStyle: .title3)
                .frame(width: side, height: side)
                .surface(.floatingControl, in: shape, isInteractive: true)
        case (_, true):
            Icon(systemImage: systemImage, coloring: .inherited, textStyle: .title3)
                .frame(width: side, height: side)
                .foregroundStyle(theme.palette[onTone].onFill)
                .background(theme.palette[onTone].fill, in: shape)
        }
    }
}

/// How an action tile is shaped and grows, and what VoiceOver hears of it: pure value code, which writes nothing to the
/// log.
enum ActionTileLook {
    /// How far the symbol's shape grows with Dynamic Type: up to twice its size.
    static let growth = DynamicTypeGrowth.twice

    /// The shape the symbol sits on in `style`: a circle, or a square with the theme's medium corners, which the theme
    /// gives tiles; the symbol alone has none, and takes a circle's for its focus.
    static func shape(_ style: ActionTile.Style, in theme: ResolvedTheme) -> SurfaceShape {
        switch style {
        case .circle, .plain: .circle
        case .square: .roundedRectangle(radius: theme.corners.medium)
        }
    }

    /// What VoiceOver adds to the tile's button, which reads its word: a toggle, selected while it's on; the count;
    /// how far the task has gone, as a whole percentage.
    static func accessibility(isToggle: Bool, isOn: Bool, badgeCount: Int, progress: Double?) -> ViewAccessibility {
        let value: ViewAccessibility.Words? = if let progress {
            PercentReading.spokenValue(progress)
        } else if badgeCount > 0 {
            .formatted(badgeCount, format: IntegerFormatStyle<Int>.number)
        } else {
            nil
        }
        var accessibility = isToggle ? ViewAccessibility.toggle(isOn: isOn) : ViewAccessibility()
        accessibility.value = value
        return accessibility
    }
}

/// What an action tile writes to the log, under "ui.action-tile": each tap. Its toggles write through
/// ``ToggleEvents`` under the same category. Never its word.
struct ActionTileEvents {
    private let log: Log

    /// The category its entries carry; a constant, read from anywhere.
    nonisolated static let category = "ui.action-tile"

    /// Events written to `log`, under the action tile's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the tile.
    func tapped() {
        log.info("tapped")
    }
}

#Preview("Action tile") {
    ThemesPreview {
        HStack {
            ActionTile("Audio", systemImage: "phone.fill") {}
            ActionTile("Video", systemImage: "video.fill") {}
            ActionTile("Mute", systemImage: "mic.slash.fill", isOn: .constant(true))
            ActionTile("Search", systemImage: "magnifyingglass", badgeCount: 3) {}
        }
        HStack {
            ActionTile("Photos", systemImage: "photo.on.rectangle", style: .square) {}
            ActionTile("Boost", systemImage: "bolt.fill", progress: 0.4) {}
            ActionTile("7-day return", systemImage: "arrow.uturn.backward", style: .plain) {}
            ActionTile("Speaker", systemImage: "speaker.wave.2.fill", isOn: .constant(false))
                .disabled(true)
        }
    }
}
