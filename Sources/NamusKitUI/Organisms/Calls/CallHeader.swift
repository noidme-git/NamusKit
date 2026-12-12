import SwiftUI

/// Who a voice call is with, and how it's going: their picture and name, then "Calling…", "Ringing…" or
/// "Reconnecting…", or the time since it connected.
///
/// ```swift
/// CallHeader(
///     contact.name,
///     image: contact.photo,
///     colorSeed: contact.id,
///     status: call.isConnected ? nil : Text("Ringing…"),
///     connectedSince: call.connectedDate,
///     note: Label("End-to-end encrypted", systemImage: "lock.fill")
/// )
/// ```
///
/// - States: ringing, connecting, reconnecting or on hold, as the app's words say; connected, its time running; ended,
///   its time stopped at `endedAt`, beside the app's words. The status and the time show side by side when both are
///   given. The name wraps rather than being cut, and the lines stack under the picture at every text size.
/// - Interactions: none; the call's controls are the screen's.
///
/// VoiceOver reads the name as a heading, then the status, then the time, which it reads when it's focused rather than
/// each second, then the note. The picture is left out: the name says who it is. It only draws, and writes nothing to
/// the log: the call's screen writes how the call goes, and a name is never logged.
///
/// Don't use it for a video call's tiles, where each person has their own: that's a participant's tile.
///
/// - Made of: an ``Avatar`` at its extra large size, the name in the display text role, the status in the secondary
///   role, a ``DurationText``, and the note in ``CaptionLabelStyle``, with ``TextMarkRoom`` at its sides and bottom.
/// - Used by: an app's voice call and incoming call screens.
public struct CallHeader: View {
    private let name: String
    private let image: Image?
    private let colorSeed: String?
    private let status: Text?
    private let connectedSince: Date?
    private let endedAt: Date?
    private let note: Label<Text, Image>?

    /// Creates a call header.
    ///
    /// - Parameters:
    ///   - name: Who the call is with: a person's or a group's name.
    ///   - image: Their picture, as the app loaded it; nil, the default, shows initials.
    ///   - colorSeed: What picks the avatar's colour, as for an ``Avatar``; the name by default.
    ///   - status: How the call is going, such as "Ringing…" or "Reconnecting…"; nil, the default, for none.
    ///   - connectedSince: When the call connected, to show the time since; nil, the default, shows none.
    ///   - endedAt: When the call ended, where the time stops; nil, the default, while it goes on.
    ///   - note: A line under the rest, such as how the call is protected; nil, the default, for none.
    public init(
        _ name: String,
        image: Image? = nil,
        colorSeed: String? = nil,
        status: Text? = nil,
        connectedSince: Date? = nil,
        endedAt: Date? = nil,
        note: Label<Text, Image>? = nil
    ) {
        self.name = name
        self.image = image
        self.colorSeed = colorSeed
        self.status = status
        self.connectedSince = connectedSince
        self.endedAt = endedAt
        self.note = note
    }

    @Environment(\.resolvedTheme) private var theme

    /// The header.
    public var body: some View {
        let tokens = theme.components.callHeader
        VStack(spacing: tokens.spacing(in: theme)) {
            Avatar(name, image: image, colorSeed: colorSeed, size: tokens.resolvedAvatarSize)
                .environment(\.avatarsNamedAround, true)
            Text(verbatim: name)
                .textRole(tokens.resolvedNameTextRole)
                .multilineTextAlignment(.center)
                .viewAccessibility(CallHeaderLook.nameAccessibility)
            if status != nil || connectedSince != nil {
                CallHeaderStatus(status: status, connectedSince: connectedSince, endedAt: endedAt)
            }
            if let note {
                note
                    .labelStyle(.caption)
                    .multilineTextAlignment(.center)
            }
        }
        // The name's heavy weight passes the sides, and the last line's marks the bottom.
        .textMarkRoom([.horizontal, .bottom])
        .viewAccessibility(CallHeaderLook.accessibility)
    }
}

/// The status and the time beside it, side by side, stacked where they don't fit.
private struct CallHeaderStatus: View {
    let status: Text?
    let connectedSince: Date?
    let endedAt: Date?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: theme.spacing.xSmall) { lines }
            VStack(spacing: theme.spacing.xxSmall) { lines }
        }
        .textRole(.secondary)
        .multilineTextAlignment(.center)
    }

    @ViewBuilder private var lines: some View {
        if let status {
            status
        }
        if let connectedSince {
            DurationText(since: connectedSince, pausedAt: endedAt)
        }
    }
}

/// What VoiceOver hears of a call header: pure value code, which writes nothing to the log.
enum CallHeaderLook {
    /// A group whose name, status, time and note keep their own elements, in the order they show.
    static let accessibility = ViewAccessibility(element: .container)

    /// The name, as a heading.
    static let nameAccessibility = ViewAccessibility(traits: .isHeader)
}

#Preview("Call header") {
    ThemesPreview {
        CallHeader("Asha Rao", status: Text(verbatim: "Ringing…"))
        CallHeader(
            "Ravi Kumar",
            connectedSince: .now.addingTimeInterval(-272),
            note: Label { Text(verbatim: "End-to-end encrypted") } icon: { Image(systemName: "lock.fill") }
        )
        CallHeader(
            "Meena",
            status: Text(verbatim: "Call ended"),
            connectedSince: .now.addingTimeInterval(-90),
            endedAt: .now
        )
    }
}
