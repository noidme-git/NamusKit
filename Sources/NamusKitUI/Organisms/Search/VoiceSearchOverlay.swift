import NamusKitCore
import SwiftUI

/// What a person sees while the app listens for a search: the app's prompt, then what it hears as it hears it, the
/// levels of their voice, and a way to stop, close or try again.
///
/// The kit never listens: the app runs speech recognition and passes its ``VoiceSearchPhase``, with the app's words
/// for each phase, the levels as they come, and the language it listens in. While listening, the prompt shows over
/// the levels, drawn as bars, with the app's stop button under them; while hearing, the transcript takes the prompt's
/// place. While the app searches, its words show over the system's spinner; after no speech or a failure, its words
/// show over "Try Again". Where the person hasn't allowed the microphone or speech recognition, the app's own view
/// shows, such as a ``PermissionPrompt`` that opens Settings. Close sits at the top throughout, beside the language,
/// which opens the app's choice of languages where it gives one. The app presents the overlay, such as in a sheet, and
/// takes it away when it's done; in a sheet, it's drawn on the theme's ``SurfaceRole/sheet`` surface.
///
/// ```swift
/// .sheet(isPresented: $isListening) {
///     VoiceSearchOverlay(
///         phase: recognizer.phase,
///         levels: recognizer.levels,
///         language: Text(recognizer.locale.localizedString(forIdentifier: recognizer.locale.identifier) ?? ""),
///         stopTitle: Text("Stop listening"),
///         onStop: recognizer.stop,
///         onCancel: { isListening = false },
///         onRetry: recognizer.start,
///         denied: {
///             PermissionPrompt("Search by voice", systemImage: "mic.fill", status: .denied) {
///                 FeatureRow("Find things faster", systemImage: "magnifyingglass")
///             } request: {} openSettings: {
///                 openURL(settingsURL)
///             }
///         }
///     )
/// }
/// ```
///
/// - States: listening; hearing, with the transcript; processing; no speech; failed; denied.
/// - Interactions: Stop; Close; Try Again; choosing a language.
///
/// As each phase starts, VoiceOver moves to its words, so the prompt and each phase are read once; while hearing, it
/// stays where it was, so the transcript is read when people go to it, never again and again as it grows. The bars
/// are hidden from VoiceOver, and stand still where motion is reduced. Close and Stop are named, Stop by the app's
/// words; VoiceOver's escape closes the overlay, as Close does. The words wrap and grow with Dynamic Type, centred,
/// and scroll where they're taller than the room, with Close and Stop kept in reach; the top row starts at the leading
/// edge, so it mirrors in right-to-left languages.
///
/// It writes to the log under "ui.voice-search-overlay": at debug each phase it shows, by name; at warning a denial; at
/// info Stop, Close, Try Again and a language chosen, by its place. Never what was heard, nor the app's words. Its
/// buttons write their own taps.
///
/// Don't use it to show a recording to send: that's a ``RecordingBar``.
///
/// - Made of: the phase's words in the title role, in a scroll view; ``WaveformBars`` of the live levels; the system's
///   spinner; a ``Chip`` of the language, in a menu of the app's ``MenuAction``s where it gives them; ``IconButton``s
///   for Close and Stop; and a `Button` in ``PrimaryButtonStyle`` for Try Again, on the sheet surface.
/// - Used by: an app's search, while it listens.
public struct VoiceSearchOverlay<Denied: View>: View {
    private let phase: VoiceSearchPhase
    private let levels: [Double]
    private let language: Text?
    private let languages: [MenuAction]
    private let stopTitle: Text
    private let onStop: () -> Void
    private let onCancel: () -> Void
    private let onRetry: () -> Void
    private let denied: Denied

    /// Creates the overlay for a search by voice.
    ///
    /// - Parameters:
    ///   - phase: Where the search is, with the app's words for it.
    ///   - levels: The loudness heard so far, oldest first, each from 0 to 1, shown while listening and hearing.
    ///   - language: The name of the language the app listens in; nil, the default, shows none.
    ///   - languages: The app's other languages to listen in, each choosing one, offered from the language; none by
    ///     default.
    ///   - stopTitle: The stop button's name, such as "Stop listening", which VoiceOver reads.
    ///   - onStop: What Stop does: stop listening and search for what was heard.
    ///   - onCancel: What Close and VoiceOver's escape do: stop listening and take the overlay away.
    ///   - onRetry: What Try Again does, after no speech or a failure: listen again.
    ///   - denied: What shows where the person hasn't allowed the microphone or speech recognition, such as a
    ///     ``PermissionPrompt``.
    public init(
        phase: VoiceSearchPhase,
        levels: [Double],
        language: Text? = nil,
        languages: [MenuAction] = [],
        stopTitle: Text,
        onStop: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        onRetry: @escaping () -> Void,
        @ViewBuilder denied: () -> Denied
    ) {
        self.phase = phase
        self.levels = levels
        self.language = language
        self.languages = languages
        self.stopTitle = stopTitle
        self.onStop = onStop
        self.onCancel = onCancel
        self.onRetry = onRetry
        self.denied = denied()
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// The phase whose words VoiceOver is moved to.
    @AccessibilityFocusState private var focused: VoiceSearchPhase.Kind?

    /// The overlay.
    public var body: some View {
        let events = VoiceSearchOverlayEvents(log: log)
        let kind = phase.kind
        let parts = VoiceSearchOverlayLook.parts(of: kind)
        VStack(spacing: theme.spacing.large) {
            HStack(spacing: theme.spacing.small) {
                languageChoice(events: events)
                Spacer(minLength: 0)
                IconButton(Text(KitWords.close), systemImage: "xmark", style: .floating) {
                    VoiceSearchOverlayLook.cancel(events: events, action: onCancel)
                }
            }
            if parts.contains(.denied) {
                denied
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // The phase's words scroll where they're taller than the room, as at the largest text sizes, and sit
                // in its middle where they're not; Close and Stop stay outside, so they're always in reach.
                ScrollView {
                    VStack(spacing: theme.spacing.medium) {
                        phase.words
                            .textRole(.title)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity)
                            .accessibilityFocused($focused, equals: kind)
                        middle(parts, events: events)
                    }
                }
                .defaultScrollAnchor(.center, for: .alignment)
                .scrollBounceBehavior(.basedOnSize)
                if parts.contains(.stop) {
                    IconButton(stopTitle, systemImage: "stop.fill", style: .primary) {
                        VoiceSearchOverlayLook.stop(events: events, action: onStop)
                    }
                }
            }
        }
        .padding(theme.spacing.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheetSurface()
        .viewAccessibility(VoiceSearchOverlayLook.accessibility) { (_: VoiceSearchOverlayAction) in
            VoiceSearchOverlayLook.cancel(events: VoiceSearchOverlayEvents(log: log), action: onCancel)
        }
        .onAppear {
            show(kind, events: events)
        }
        .onChange(of: kind) { _, kind in
            show(kind, events: VoiceSearchOverlayEvents(log: log))
        }
    }

    /// The language, where the app gives one: a chip, in a menu of the app's languages where it gives them.
    @ViewBuilder
    private func languageChoice(events: VoiceSearchOverlayEvents) -> some View {
        if let language {
            if languages.isEmpty {
                Chip(language, systemImage: "globe")
            } else {
                Menu {
                    ForEach(languages) { item in
                        MenuActionButton(item: item) {
                            VoiceSearchOverlayLook.chooseLanguage(item.id, in: languages, events: events)
                        }
                    }
                } label: {
                    Chip(language, systemImage: "globe")
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// What shows under the phase's words: the bars, standing still where motion is reduced, the spinner, or Try Again.
    @ViewBuilder
    private func middle(_ parts: [VoiceSearchOverlayLook.Part], events: VoiceSearchOverlayEvents) -> some View {
        if parts.contains(.bars) {
            if let live = VoiceSearchOverlayLook.liveLevels(levels, motion: theme.motion) {
                WaveformBars(liveLevels: live)
            } else {
                WaveformBars(levels: [])
            }
        } else if parts.contains(.spinner) {
            ProgressView()
                .viewAccessibility(.hidden)
        } else if parts.contains(.retry) {
            Button {
                VoiceSearchOverlayLook.retry(events: events, action: onRetry)
            } label: {
                Text(KitWords.tryAgain)
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }

    /// Writes `kind` as it shows, and moves VoiceOver to its words where it should be read now.
    private func show(_ kind: VoiceSearchPhase.Kind, events: VoiceSearchOverlayEvents) {
        VoiceSearchOverlayLook.shown(kind, events: events)
        if VoiceSearchOverlayLook.movesFocus(to: kind) {
            focused = kind
        }
    }
}

#Preview {
    ThemesPreview {
        VoiceSearchOverlay(
            phase: .hearing(transcript: Text(verbatim: "red running shoes")),
            levels: [0.2, 0.5, 0.9, 0.6, 0.3, 0.7, 0.4],
            language: Text(verbatim: "English (India)"),
            stopTitle: Text(verbatim: "Stop listening"),
            onStop: {},
            onCancel: {},
            onRetry: {},
            denied: { Text(verbatim: "Allow the microphone in Settings") }
        )
        .frame(width: 340, height: 480)
    }
}
