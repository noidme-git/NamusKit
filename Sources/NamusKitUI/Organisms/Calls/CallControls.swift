import NamusKitCore
import SwiftUI

/// A call's controls, as a row of tiles: mute the microphone, put the sound on the speaker or choose where it goes,
/// turn the camera on and flip it, add people, end the call; Accept and Decline while a call rings here; Call again and
/// Close on the screen after a call that didn't happen or dropped.
///
/// ```swift
/// CallControls(
///     [
///         CallControls.Item(.mute, isOn: call.isMuted),
///         CallControls.Item(.speaker, isOn: call.isOnSpeaker),
///         CallControls.Item(.camera, isOn: call.isCameraOn, isEnabled: call.canUseCamera),
///         CallControls.Item(.end)
///     ],
///     backdrop: call.hasVideo ? .media : .content,
///     isShown: call.hasVideo ? $controlsShown : nil
/// ) { control in
///     call.press(control)
/// }
/// ```
///
/// The app lists the controls the call offers now, in their order, each with whether it's on and whether it can be
/// used, and does what each asks: the kit keeps no call state. A tap on a toggle asks the app to turn it over, and the
/// item the app gives back shows that it did. While the app lists where the sound can go, as it does once a person
/// connects headphones, the speaker becomes a menu of those places, showing the chosen one's symbol.
///
/// On a screen of its own, the app shows hidden controls again with a tap anywhere on the call. Over a
/// ``ParticipantGrid`` that focuses people, add that tap with `simultaneousGesture(_:)`, so it runs beside a tile's
/// own; a grid that doesn't focus anyone takes no taps, and `onTapGesture(perform:)` does as well:
///
/// ```swift
/// ZStack(alignment: .bottom) {
///     ParticipantGrid(call.people, you: call.you, focused: $focused) { person in
///         ParticipantTile(person.name, video: person.video)
///     }
///     .simultaneousGesture(TapGesture().onEnded { controlsShown = true })
///     CallControls(items, backdrop: .media, isShown: $controlsShown) { control in
///         call.press(control)
///     }
/// }
/// ```
///
/// In a ``CallTemplate``, which hides and shows its own controls, the grid goes in its stage and the controls in its
/// controls, without `isShown`.
///
/// - States: a voice call's controls, a video call's, a call ringing here (Decline, Accept), the screen after a call
///   (Close, Call again); each toggle on or off; a control the call can't use yet, dimmed in its place; hidden, on a
///   video call. Accept and Call again fill their circle in the answer's tone, Decline and End call in the end's, as
///   ``CallControlsTokens`` say, and a toggle that's on fills its circle in the action tile's on tone. Over a video
///   the tiles sit on a legibility scrim, their circles on the theme's surface over media.
/// - Interactions: a tap runs a control, or asks the app to turn a toggle over; the audio menu chooses where the sound
///   goes. Given `isShown`, the controls hide after `idleTime` without a tap, fading in the theme's motion, and the
///   screen shows them again on a tap; never while VoiceOver or Switch Control runs, and they show again when either
///   starts. Nor while keyboard focus is on a tile, or while the speaker is the audio menu: the system doesn't say
///   when a menu opens, so the controls stay while one could be open.
///
/// VoiceOver reads the controls in the order the app lists them, each by its word: a toggle as a toggle, selected
/// while it's on, and the audio menu as a button named "Audio", with the chosen place as its value. Voice Control
/// answers to the words. The tiles sit in one row, centred, drawing closer together before they wrap onto more lines,
/// as they do at larger text sizes; they grow with Dynamic Type, in either direction.
///
/// It writes to the log under "ui.call-controls": at info, each control tapped and each toggle with what it turns to,
/// by the control's name, and each place chosen for the sound, by its position in the menu; at debug, the controls
/// hiding and showing again. Never the app's words or a place's identifier. Each tile also writes its own, under
/// "ui.action-tile".
///
/// Don't use it for a contact page's call buttons, which are ``ActionTile``s the page lays out, or for a call shown
/// small while people use the rest of the app, which is an ``OngoingBar``.
///
/// - Made of: ``ActionTile``s in a row that draws them closer before it wraps, on a `legibilityScrim(edge:)` over a
///   video.
/// - Used by: an app's call screens.
public struct CallControls: View {
    /// A control on a call's screen.
    public enum Control: Sendable, Hashable, CaseIterable {
        /// Answers the call ringing here: "Accept".
        case answer
        /// Turns down the call ringing here: "Decline".
        case decline
        /// Hangs up, or stops a call still ringing at the other end: "End call".
        case end
        /// Turns the microphone off and on: "Mute".
        case mute
        /// Puts the sound on the loudspeaker and takes it off: "Speaker", or, while the app lists where the sound can
        /// go, a menu of those places: "Audio".
        case speaker
        /// Turns the camera on and off: "Camera".
        case camera
        /// Switches between the front and back cameras: "Flip".
        case flipCamera
        /// Asks someone else to join the call: "Add people".
        case addParticipant
        /// Calls the same person again, after a call that didn't happen or dropped: "Call again".
        case callAgain
        /// Closes the screen after a call: "Close".
        case close

        /// Whether the control turns something on and off: mute, speaker and camera.
        public var isToggle: Bool {
            switch self {
            case .mute, .speaker, .camera: true
            case .answer, .decline, .end, .flipCamera, .addParticipant, .callAgain, .close: false
            }
        }
    }

    /// One control, as the call offers it now: whether it's on, and whether it can be used. A control the call can't
    /// use yet shows dimmed in its place, so the others don't move.
    public struct Item: Sendable, Hashable, Identifiable {
        /// The control.
        public let control: Control
        /// Whether the control is on: muted, on the speaker, the camera on. Always false for a control that isn't a
        /// toggle.
        public let isOn: Bool
        /// Whether the control can be used now.
        public let isEnabled: Bool

        /// Creates a control as the call offers it now.
        ///
        /// - Parameters:
        ///   - control: The control.
        ///   - isOn: Whether it's on; ignored, as false, for a control that isn't a toggle. False by default.
        ///   - isEnabled: Whether it can be used now. True by default.
        public init(_ control: Control, isOn: Bool = false, isEnabled: Bool = true) {
            self.control = control
            self.isOn = control.isToggle && isOn
            self.isEnabled = isEnabled
        }

        /// The control, which the row shows once.
        public var id: Control {
            control
        }
    }

    /// A place a call's sound can go, such as the phone's earpiece, its loudspeaker or headphones, in the app's words.
    public struct AudioOutput: Sendable, Identifiable {
        /// What identifies the place to the app. The log never writes it.
        public let id: String
        /// The place's words, as the menu lists them, such as a device's name.
        public let title: Text
        /// The SF Symbol beside the words, and on the menu's tile while the place is chosen.
        public let systemImage: String
        /// Whether the sound goes there now.
        public let isChosen: Bool

        /// Creates a place a call's sound can go.
        ///
        /// - Parameters:
        ///   - id: What identifies the place to the app.
        ///   - title: The place's words, in the app's words.
        ///   - systemImage: The SF Symbol beside the words.
        ///   - isChosen: Whether the sound goes there now. False by default.
        public init(id: String, title: Text, systemImage: String, isChosen: Bool = false) {
            self.id = id
            self.title = title
            self.systemImage = systemImage
            self.isChosen = isChosen
        }
    }

    private let items: [Item]
    private let audioOutputs: [AudioOutput]
    private let backdrop: FloatingButtonStyle.Backdrop
    private let isShown: Binding<Bool>?
    private let idleTime: Duration
    private let perform: (Control) -> Void
    private let chooseAudioOutput: (AudioOutput.ID) -> Void

    /// Creates a call's controls.
    ///
    /// - Parameters:
    ///   - items: The controls the call offers now, in order.
    ///   - audioOutputs: Where the sound can go, while a person has connected a device of their own, such as
    ///     headphones; the speaker shows as a menu of them. Empty, the default, while the earpiece and the
    ///     loudspeaker are all there is, and the speaker is a toggle.
    ///   - backdrop: What the controls sit over: the app's content by default, or a video.
    ///   - isShown: Whether the controls show, on a call whose controls hide, such as a video call: they set it to
    ///     false after `idleTime` without a tap, and the screen sets it to true on a tap. Nil, the default, for
    ///     controls that always show.
    ///   - idleTime: How long the controls wait without a tap before they hide; five seconds by default.
    ///   - perform: What a control asks of the app: a toggle asks it to turn the control over.
    ///   - chooseAudioOutput: Sends the sound to the place with this identifier, chosen in the audio menu.
    public init(
        _ items: [Item],
        audioOutputs: [AudioOutput] = [],
        backdrop: FloatingButtonStyle.Backdrop = .content,
        isShown: Binding<Bool>? = nil,
        idleTime: Duration = .seconds(5),
        perform: @escaping (Control) -> Void,
        chooseAudioOutput: @escaping (AudioOutput.ID) -> Void = { _ in }
    ) {
        self.items = items
        self.audioOutputs = audioOutputs
        self.backdrop = backdrop
        self.isShown = isShown
        self.idleTime = idleTime
        self.perform = perform
        self.chooseAudioOutput = chooseAudioOutput
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.viewClock) private var clock
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning
    @Environment(\.accessibilitySwitchControlEnabled) private var isSwitchControlRunning
    @EnvironmentLog private var log
    /// How many times a person used a control: each use starts the idle time again.
    @State private var uses = 0
    /// The control keyboard focus is on, if any: the controls don't hide from under it.
    @FocusState private var focusedControl: Control?

    /// The controls.
    public var body: some View {
        let shown = isShown?.wrappedValue ?? true
        let assistiveTechnologyRuns = isVoiceOverRunning || isSwitchControlRunning
        let wait = IdleWait(
            isShown: isShown?.wrappedValue,
            uses: uses,
            assistive: assistiveTechnologyRuns,
            isChoosing: items.contains { CallControlsLook.showsAudioMenu(for: $0, outputs: audioOutputs) },
            isFocused: focusedControl != nil
        )
        ZStack {
            if shown {
                row
                    .motionTransition(.opacity)
            }
        }
        .motion(.standard, value: shown)
        .task(id: wait) {
            await hideWhenIdle(wait)
        }
        .onChange(of: shown) { _, shown in
            CallControlsEvents(log: log).changed(isShown: shown)
        }
        .onChange(of: assistiveTechnologyRuns, initial: true) { _, runs in
            if CallControlsLook.showsAgain(isShown: isShown?.wrappedValue, assistiveTechnologyRuns: runs) {
                isShown?.wrappedValue = true
            }
        }
    }

    /// Waits the idle time on the view's clock while the controls show and nothing holds them, then hides them; a
    /// change to `wait`, such as a use or VoiceOver starting, cancels the wait and starts another.
    private func hideWhenIdle(_ wait: IdleWait) async {
        guard CallControlsLook.waitsToHide(
            isShown: wait.isShown,
            assistiveTechnologyRuns: wait.assistive,
            isChoosing: wait.isChoosing,
            isFocused: wait.isFocused
        ) else { return }
        if await CallControlsLook.idles(for: idleTime, stopwatch: clock.stopwatch()) {
            isShown?.wrappedValue = false
        }
    }

    /// The tiles in one row, centred, closer together before they wrap onto more lines, on a scrim over a video.
    private var row: some View {
        let tokens = theme.components.callControls
        let metrics = CallControlsMetrics(tokens, in: theme)
        return FlowLayout(
            alignment: .center,
            spacing: metrics.spacing,
            minimumSpacing: metrics.minimumSpacing,
            lineSpacing: metrics.spacing
        ) {
            ForEach(items) { item in
                tile(for: item, tokens: tokens)
                    .disabled(!item.isEnabled)
                    .focused($focusedControl, equals: item.control)
            }
        }
        .padding(.horizontal, metrics.sidePadding)
        .padding(.vertical, metrics.endPadding)
        .frame(maxWidth: .infinity)
        .modifier(CallControlsBackdrop(backdrop: backdrop))
    }

    /// The tile for `item`: the audio menu, a toggle, or a button, filled where the control answers or ends the call.
    @ViewBuilder
    private func tile(for item: Item, tokens: CallControlsTokens) -> some View {
        let face = CallControlsLook.face(of: item.control)
        if CallControlsLook.showsAudioMenu(for: item, outputs: audioOutputs) {
            ActionTile(
                Text(CallControlsLook.audioTitle),
                systemImage: CallControlsLook.audioSymbol(outputs: audioOutputs),
                choices: audioOutputs.map {
                    ActionTile.Choice(id: $0.id, title: $0.title, systemImage: $0.systemImage)
                },
                selection: audioSelection
            )
            .drawn(over: backdrop)
        } else if item.control.isToggle {
            ActionTile(Text(face.title), systemImage: face.systemImage, isOn: turning(item))
                .drawn(over: backdrop)
        } else {
            ActionTile(Text(face.title), systemImage: face.systemImage) {
                uses += 1
                Self.tap(item.control, events: CallControlsEvents(log: log), perform: perform)
            }
            .drawn(over: backdrop, fill: CallControlsLook.fill(of: item.control, tokens: tokens))
        }
    }

    /// Whether `item` is on; turning it over asks the app to, which gives back an item that's on or off.
    private func turning(_ item: Item) -> Binding<Bool> {
        Binding(
            get: { item.isOn },
            set: { isOn in
                uses += 1
                Self.toggle(item.control, to: isOn, events: CallControlsEvents(log: log), perform: perform)
            }
        )
    }

    /// The place the sound goes, for the audio menu's checkmark; choosing one passes it to the app.
    private var audioSelection: Binding<String> {
        Binding(
            get: { CallControlsLook.chosenOutput(in: audioOutputs) },
            set: { id in
                uses += 1
                Self.choose(id, in: audioOutputs, events: CallControlsEvents(log: log), choose: chooseAudioOutput)
            }
        )
    }

    /// What a tap on a control that acts once does: writes which, then asks the app to run it.
    static func tap(_ control: Control, events: CallControlsEvents, perform: (Control) -> Void) {
        events.tapped(control)
        perform(control)
    }

    /// What turning a toggle does: writes which, and what it turns to, then asks the app to turn it over.
    static func toggle(_ control: Control, to isOn: Bool, events: CallControlsEvents, perform: (Control) -> Void) {
        events.toggled(control, isOn: isOn)
        perform(control)
    }

    /// What choosing a place for the sound does: writes its position among `outputs`, never its words or identifier,
    /// then passes its identifier to the app.
    static func choose(
        _ id: AudioOutput.ID,
        in outputs: [AudioOutput],
        events: CallControlsEvents,
        choose: (AudioOutput.ID) -> Void
    ) {
        events.chose(audioOutputAt: outputs.firstIndex { $0.id == id })
        choose(id)
    }
}

/// What restarts the wait before the controls hide: their showing, each use, VoiceOver or Switch Control starting or
/// stopping, the audio menu coming or going, and keyboard focus reaching a tile or leaving the tiles.
private struct IdleWait: Equatable {
    let isShown: Bool?
    let uses: Int
    let assistive: Bool
    let isChoosing: Bool
    let isFocused: Bool
}

/// The scrim under the tiles over a video, so their words read on any picture; nothing over the app's content.
private struct CallControlsBackdrop: ViewModifier {
    let backdrop: FloatingButtonStyle.Backdrop

    @ViewBuilder
    func body(content: Content) -> some View {
        switch backdrop {
        case .content: content
        case .media: content.legibilityScrim(edge: .bottom)
        }
    }
}

#Preview("Call controls") {
    ThemesPreview {
        CallControls(
            [.init(.mute, isOn: true), .init(.speaker), .init(.camera), .init(.end)]
        ) { _ in }
        CallControls([.init(.decline), .init(.answer)]) { _ in }
        MediaBackdrop {
            CallControls(
                [.init(.mute), .init(.speaker), .init(.camera, isOn: true), .init(.flipCamera), .init(.end)],
                audioOutputs: [
                    .init(id: "phone", title: Text(verbatim: "Phone"), systemImage: "iphone"),
                    .init(
                        id: "headphones",
                        title: Text(verbatim: "Headphones"),
                        systemImage: "headphones",
                        isChosen: true
                    )
                ],
                backdrop: .media
            ) { _ in }
        }
    }
}
