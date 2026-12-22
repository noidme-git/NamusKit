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
///   well as colour; with a count, as a ``Badge``; with a ring that fills with a task's progress; with the app's
///   picture in the symbol's shape, such as a service's logo, once it has loaded through the app's image loader, the
///   symbol showing until then and wherever it fails; disabled, as `.disabled(true)` makes it, in the theme's disabled
///   opacity. The symbol's shape grows with Dynamic Type, up to twice its size, and the word wraps under it.
/// - Interactions: a tap runs `action`, or flips `isOn` with the theme's selection haptic, which a change the app makes
///   to `isOn`, such as a call muted from another device, doesn't play.
///
/// VoiceOver reads it as a button named by its word, or as a toggle, selected while it's on, then the count or how far
/// the task has gone; Voice Control answers to the word. Activating it, as VoiceOver's double tap, Voice Control's
/// "Tap" and Full Keyboard Access do, runs its tap as a touch does, so it's written alike; a disabled tile never acts.
/// It shows the theme's focus ring and takes taps over at least ``HitArea/minimumSize``. It writes to the log under
/// "ui.action-tile", at info, each tap, and each toggle with the value it turns to, and at debug each change to a
/// toggle, by a person or by the app: never its word. Its picture writes its loads under "ui.loaded-image". The screen
/// around it writes which action it was.
///
/// Don't use it for a list's actions, which are rows, or for a symbol without a word: that's an ``IconButton``.
///
/// - Made of: an ``Icon`` on the theme's floating control surface, or an ``IconTile`` in the tokens' tone, a word in
///   the caption text role, a ``Badge``, a progress view in ``RingProgressViewStyle``, a ``LoadedImage`` for the app's
///   picture, and ``TextMarkRoom`` around the word; for a tile that chooses, a system `Menu` holding an inline
///   `Picker`.
/// - Used by: ``CallControls``, and an app's contact pages, attach sheets and product pages.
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

    /// One of the choices a tile that chooses lists in its menu, such as a place a call's sound can go: what
    /// identifies it in the selection, its words, and its symbol.
    struct Choice: Identifiable, Sendable {
        /// What identifies the choice in the selection. The log never writes it.
        let id: String
        /// The choice's words, as the menu lists them.
        let title: Text
        /// The SF Symbol beside the words in the menu.
        let systemImage: String
    }

    /// What a tap does: an action, flipping a value, or opening a menu of choices.
    private enum Kind {
        case action(() -> Void)
        case toggle(Binding<Bool>)
        case choice([Choice], selection: Binding<String>)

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
    /// What the tile floats over: the app's content, unless a row of the kit's controls puts it over a picture.
    private var backdrop = FloatingButtonStyle.Backdrop.content
    /// A tone the symbol's shape is filled in whatever the tile's state; nil fills it only while a toggle is on.
    private var fill: Tone?
    /// The app's picture in the symbol's shape, such as a service's logo, shown once it loads; nil for the symbol.
    var image: ImageReference?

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

    /// Creates a tile that opens a menu of `choices`, with a checkmark on the chosen one, such as where a call's sound
    /// goes: a row of the kit's controls shows the chosen choice's symbol on it.
    ///
    /// - Parameters:
    ///   - title: Its word.
    ///   - systemImage: The SF Symbol over the word.
    ///   - choices: What the menu lists, in order.
    ///   - selection: The identifier of the chosen choice.
    init(_ title: Text, systemImage: String, choices: [Choice], selection: Binding<String>) {
        self.title = title
        self.systemImage = systemImage
        style = .circle
        kind = .choice(choices, selection: selection)
        badgeCount = 0
        progress = nil
    }

    /// The tile as a row of the kit's controls draws it: over `backdrop`, and with its symbol's shape filled in `fill`
    /// whatever its state, as a call's accept and end are.
    func drawn(over backdrop: FloatingButtonStyle.Backdrop, fill: Tone? = nil) -> ActionTile {
        var tile = self
        tile.backdrop = backdrop
        tile.fill = fill
        return tile
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentLog private var log
    /// The flips a person made, each marked with the theme's selection haptic: a change the app makes to a toggle
    /// plays none.
    @State private var flips = 0

    /// The tile.
    public var body: some View {
        if case .choice(let choices, let selection) = kind {
            menu(choices, selection: selection)
        } else {
            button
        }
    }

    /// A tile that runs an action or flips a value: a button.
    private var button: some View {
        let isOn = if case .toggle(let isOn) = kind { isOn.wrappedValue } else { false }
        let isEnabled = isEnabled
        return Button {
            run()
        } label: {
            face(isOn: isOn)
        }
        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
        .viewAccessibility(ActionTileLook.accessibility(
            isToggle: kind.isToggle,
            isOn: isOn,
            badgeCount: badgeCount,
            progress: progress
        )) { (_: ActionTileAction) in
            // A disabled tile never acts, however it's asked.
            if isEnabled {
                run()
            }
        }
        .haptic(.selection, trigger: flips)
        .onChange(of: isOn) { _, isOn in
            ToggleEvents(log: log, category: ActionTileEvents.category).changed(isOn: isOn)
        }
    }

    /// A tile that chooses: the system's menu, listing `choices` with a checkmark on the chosen one, and read as a
    /// button named by the tile's word, with the chosen choice's words as its value.
    private func menu(_ choices: [Choice], selection: Binding<String>) -> some View {
        let log = log
        let choosing = Binding(
            get: { selection.wrappedValue },
            set: { id in Self.choose(id, in: choices, selection: selection, events: ActionTileEvents(log: log)) }
        )
        return Menu {
            Picker(selection: choosing) {
                ForEach(choices) { choice in
                    Label {
                        choice.title
                    } icon: {
                        Image(systemName: choice.systemImage)
                    }
                    .tag(choice.id)
                }
            } label: {
                title
            }
            .pickerStyle(.inline)
        } label: {
            face(isOn: false)
        }
        .menuStyle(.button)
        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
        .viewAccessibility(ActionTileLook.choiceAccessibility(
            chosen: choices.first { $0.id == selection.wrappedValue }?.title
        ))
    }

    /// The tile's symbol on its shape, with its count and ring, and its word under it.
    private func face(isOn: Bool) -> ActionTileFace {
        ActionTileFace(
            title: title,
            systemImage: systemImage,
            image: image,
            style: style,
            isOn: isOn,
            badgeCount: badgeCount,
            progress: progress,
            backdrop: backdrop,
            fill: fill
        )
    }

    /// What a tap does, by touch or activated: runs the action, or turns the toggle over, and writes which.
    private func run() {
        switch kind {
        case .action(let action): Self.tap(events: ActionTileEvents(log: log), action: action)
        case .toggle(let isOn):
            flips += 1
            ToggleEvents(log: log, category: ActionTileEvents.category).toggle(isOn)
        case .choice: break
        }
    }

    /// What a tap on an action tile does: writes it, then runs `action`.
    static func tap(events: ActionTileEvents, action: () -> Void) {
        events.tapped()
        action()
    }

    /// What choosing `id` in a tile's menu does: writes its place among `choices`, never its words or identifier, then
    /// sets `selection`.
    static func choose(_ id: String, in choices: [Choice], selection: Binding<String>, events: ActionTileEvents) {
        events.chosen(index: choices.firstIndex { $0.id == id })
        selection.wrappedValue = id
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
