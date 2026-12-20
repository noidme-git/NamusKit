import NamusKitCore
import SwiftUI

/// The bar at the bottom of a conversation where a person writes: a field that grows with what's typed up to a few
/// lines, then scrolls; attach and camera buttons where the app offers them; and the app's send button. Above the
/// field, the app's accessory, such as a quote of the message being replied to, a link's preview or suggestions.
///
/// The app keeps the draft and decides everything sent: the composer shows the draft in its field and hands each tap
/// to the app. While a voice message records, the app's recording bar takes the place of the field and its buttons,
/// and the send button stays beside it, since it holds the recording's gesture. Where a person can't write, such as in
/// a group only its admins write to, the app's reason takes the place of everything.
///
/// ```swift
/// Composer("Message", text: $draft, onAttach: showAttachments, onCamera: openCamera) {
///     if let quote = replyingTo {
///         QuoteBar(quote) { replyingTo = nil }
///     }
/// } recording: {
///     if let phase = recorder.phase {
///         RecordingBar(phase: phase, levels: recorder.levels) { recorder.discard() }
///     }
/// } send: {
///     SendButton(mode: draft.isEmpty ? .record : .send) { send() } onRecord: { recorder.handle($0) }
/// }
/// ```
///
/// - States: empty, typing, with an accessory (replying, editing, a link's preview, suggestions), recording, read only,
///   and disabled, as `.disabled(true)` makes it. The camera shows beside an empty draft and gives its room to the
///   words once something is typed.
/// - Interactions: typing; attach; the camera; whatever the accessory and the send button offer.
///
/// VoiceOver reads the accessory first, then attach, the field, named by its placeholder, the camera, and the send
/// button; read only, the reason alone. The buttons take taps over at least ``HitArea/minimumSize`` and show the
/// theme's focus ring under a keyboard. Every part mirrors in right-to-left languages and grows with Dynamic Type; the
/// field wraps what's typed rather than cutting it short. Its padding, spacing and the lines its field grows to come
/// from ``ComposerTokens``.
///
/// It writes to the log under "ui.composer": at debug its field's focus, as every field writes it, and the accessory
/// and a recording as they come and go; at info each tap on attach and the camera; at notice whether it's read only
/// as that shows and changes. Never the draft, its length, or what the accessory or the reason say. The parts in its
/// slots write their own.
///
/// Don't use it for a form's long text, such as a review: that's a field with a ``FormField``.
///
/// - Made of: a vertical `TextField` with the kit's `fieldSurface(isFocused:isInvalid:)`, ``IconButton``s, the app's
///   accessory, recording bar and send button, and the reason in a text role, on the bar `surface(_:)`.
/// - Used by: an app's conversation screens, and a reply to an update or a profile.
public struct Composer<Accessory: View, Recording: View, Send: View>: View {
    private let placeholder: Text
    @Binding private var text: String
    private let readOnlyReason: Text?
    private let onAttach: (() -> Void)?
    private let onCamera: (() -> Void)?
    private let accessory: Accessory
    private let recording: Recording
    private let send: Send

    /// Creates a composer whose field's placeholder is a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - placeholderKey: What the empty field shows, such as "Message", which names it for VoiceOver too.
    ///   - text: The draft.
    ///   - readOnlyReason: Why the person can't write here, shown in place of the field; nil, the default, while they
    ///     can.
    ///   - onAttach: What attach does, such as offering photos and files; nil, the default, for no attach button.
    ///   - onCamera: What the camera does, such as opening it; nil, the default, for no camera button.
    ///   - accessory: What shows above the field, such as a ``QuoteBar`` or ``SuggestionChips``; nothing for none.
    ///   - recording: What takes the field's place while a voice message records, such as a ``RecordingBar``;
    ///     nothing while none does.
    ///   - send: The send button, such as a ``SendButton``.
    public init(
        _ placeholderKey: LocalizedStringKey,
        text: Binding<String>,
        readOnlyReason: Text? = nil,
        onAttach: (() -> Void)? = nil,
        onCamera: (() -> Void)? = nil,
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder recording: () -> Recording,
        @ViewBuilder send: () -> Send
    ) {
        self.init(
            Text(placeholderKey),
            text: text,
            readOnlyReason: readOnlyReason,
            onAttach: onAttach,
            onCamera: onCamera,
            accessory: accessory,
            recording: recording,
            send: send
        )
    }

    /// Creates a composer whose field's placeholder is a localized string resource, such as one from a package's own
    /// bundle.
    @_disfavoredOverload
    public init(
        _ placeholderResource: LocalizedStringResource,
        text: Binding<String>,
        readOnlyReason: Text? = nil,
        onAttach: (() -> Void)? = nil,
        onCamera: (() -> Void)? = nil,
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder recording: () -> Recording,
        @ViewBuilder send: () -> Send
    ) {
        self.init(
            Text(placeholderResource),
            text: text,
            readOnlyReason: readOnlyReason,
            onAttach: onAttach,
            onCamera: onCamera,
            accessory: accessory,
            recording: recording,
            send: send
        )
    }

    /// Creates a composer whose field's placeholder is a `Text` you have formatted.
    ///
    /// - Parameters:
    ///   - placeholder: What the empty field shows, which names it for VoiceOver too.
    ///   - text: The draft.
    ///   - readOnlyReason: Why the person can't write here, shown in place of the field; nil, the default, while they
    ///     can.
    ///   - onAttach: What attach does; nil, the default, for no attach button.
    ///   - onCamera: What the camera does; nil, the default, for no camera button.
    ///   - accessory: What shows above the field; nothing for none.
    ///   - recording: What takes the field's place while a voice message records; nothing while none does.
    ///   - send: The send button.
    public init(
        _ placeholder: Text,
        text: Binding<String>,
        readOnlyReason: Text? = nil,
        onAttach: (() -> Void)? = nil,
        onCamera: (() -> Void)? = nil,
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder recording: () -> Recording,
        @ViewBuilder send: () -> Send
    ) {
        self.placeholder = placeholder
        _text = text
        self.readOnlyReason = readOnlyReason
        self.onAttach = onAttach
        self.onCamera = onCamera
        self.accessory = accessory()
        self.recording = recording()
        self.send = send()
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @FocusState private var isFocused: Bool

    /// The bar.
    public var body: some View {
        let metrics = ComposerMetrics(theme.components.composer, in: theme)
        let events = ComposerEvents(log: log)
        VStack(alignment: .leading, spacing: metrics.spacing) {
            if let readOnlyReason {
                readOnlyReason
                    .textRole(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
            } else {
                Group(subviews: accessory) { parts in
                    if !parts.isEmpty {
                        VStack(alignment: .leading, spacing: metrics.spacing) {
                            parts
                        }
                        .onAppear { events.accessoryChanged(isShown: true) }
                        .onDisappear { events.accessoryChanged(isShown: false) }
                    }
                }
                HStack(alignment: .bottom, spacing: metrics.spacing) {
                    Group(subviews: recording) { parts in
                        if parts.isEmpty {
                            field(metrics: metrics, events: events)
                        } else {
                            VStack(spacing: 0) {
                                parts
                            }
                            .frame(maxWidth: .infinity)
                            .onAppear { events.recordingChanged(isShown: true) }
                            .onDisappear { events.recordingChanged(isShown: false) }
                        }
                    }
                    send
                }
            }
        }
        .padding(metrics.padding)
        .surface(.bar, extendingInto: .bottom)
        .onChange(of: readOnlyReason != nil, initial: true) { wasReadOnly, isReadOnly in
            // As it shows, only a read-only composer writes; after that, every change.
            if isReadOnly || wasReadOnly != isReadOnly {
                events.readOnlyChanged(isReadOnly: isReadOnly)
            }
        }
    }

    /// Attach, the field and the camera.
    private func field(metrics: ComposerMetrics, events: ComposerEvents) -> some View {
        HStack(alignment: .bottom, spacing: metrics.spacing) {
            if let onAttach {
                IconButton(Text(ComposerLook.attachWords), systemImage: ComposerLook.attachSymbol) {
                    ComposerLook.tap(.attach, events: events, action: onAttach)
                }
            }
            TextField(text: $text, prompt: placeholder, axis: .vertical) {
                placeholder
            }
            .lineLimit(1...metrics.maximumLines)
            .textRole(.body)
            .focused($isFocused)
            .fieldSurface(isFocused: isFocused, isInvalid: false, category: ComposerEvents.category)
            if let onCamera, ComposerLook.showsCamera(text) {
                IconButton(Text(KitWords.camera), systemImage: ComposerLook.cameraSymbol) {
                    ComposerLook.tap(.camera, events: events, action: onCamera)
                }
            }
        }
    }
}

#Preview("Composer") {
    @Previewable @State var draft = ""
    @Previewable @State var typed = "Meet at the station at six, by the clock tower"
    let nothing = {}
    ThemesPreview {
        VStack(spacing: 0) {
            Composer("Message", text: $draft, onAttach: nothing, onCamera: nothing) {
            } recording: {
            } send: {
                SendButton(mode: draft.isEmpty ? .record : .send) {}
            }
            Composer("Message", text: $typed, onAttach: nothing, onCamera: nothing) {
                QuoteBar(
                    QuoteSummary(
                        author: Text(verbatim: "Asha"),
                        colorSeed: "asha",
                        content: .available(kind: .text, excerpt: Text(verbatim: "Where are you?"))
                    )
                ) {}
            } recording: {
            } send: {
                SendButton(mode: .send) {}
            }
            Composer("Message", text: $draft, readOnlyReason: Text(verbatim: "Only admins can send messages")) {
            } recording: {
            } send: {
                SendButton(mode: .send) {}
            }
        }
        .frame(width: 390)
    }
}
