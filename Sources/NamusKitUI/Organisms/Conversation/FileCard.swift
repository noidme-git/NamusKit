import NamusKitCore
import SwiftUI

/// A document someone sent, as a conversation or a list shows it: its type's symbol, its name, and a line about it,
/// such as "PDF · 12 pages · 2.4 MB". Until the file is on the device, the transfer's control sits beside it, to
/// download it, stop it or try again; a tap on the card opens the file.
///
/// The app passes what it knows of the file and the words of the line, and opens the file itself, such as in Quick
/// Look. The card draws on the surface it sits on, such as a ``Bubble``'s or a list's row, and has none of its own.
///
/// ```swift
/// Bubble(side: .leading, date: message.date) {
///     FileCard(file.name, detail: Text(file.summary), systemImage: file.symbol, transfer: file.transfer) {
///         preview(file)
///     } onStartTransfer: {
///         downloads.start(file)
///     }
/// }
/// ```
///
/// - States: the six of ``TransferState``: not started, waiting, moving, failed or stopped, each with the transfer's
///   control, which the ``TransferOverlay`` draws, on the card rather than over a picture; and on the device, without
///   it. A download, the default, or something the person sends (``TransferOverlay/Direction``).
/// - Interactions: a tap on the card runs `onOpen`; the control's button starts, stops or retries the transfer.
///
/// VoiceOver reads the card as one button, by the file's name, with the line about it as its value; Voice Control
/// answers to the name. The transfer's control follows as a button of its own, "Download, 2.4 MB" or "Try Again". The
/// name wraps onto two lines and is shortened in the middle past them, so its extension stays in sight; the line
/// about it wraps. It mirrors in right-to-left languages and grows with Dynamic Type. The space between its parts
/// comes from ``FileCardTokens``.
///
/// It writes to the log under "ui.file-card", at info, each tap that opens the file; never its name, its type or its
/// size. The transfer's control writes its own.
///
/// Don't use it for a photo or a video, which show a picture: that's a ``MediaThumbnail``.
///
/// - Made of: an ``Icon`` in the accent, the name and the line in text roles, and a ``TransferOverlay`` drawn on the
///   card.
/// - Used by: an app's message bubbles for a document, and its lists of a conversation's files.
public struct FileCard: View {
    private let name: String
    private let detail: Text?
    private let systemImage: String
    private let transfer: TransferState
    private let direction: TransferOverlay.Direction
    private let onOpen: () -> Void
    private let onStartTransfer: () -> Void
    private let onCancelTransfer: () -> Void
    private let onRetryTransfer: () -> Void

    /// Creates a file's card.
    ///
    /// - Parameters:
    ///   - name: The file's name, shown as it is.
    ///   - detail: A line about the file, such as its type, its pages and its size; none by default.
    ///   - systemImage: The symbol of the file's type, such as "doc.richtext" for a PDF; a document by default.
    ///   - transfer: Where the file is, as the app's transfer code reports it; on the device by default.
    ///   - direction: Which way it goes; a download by default.
    ///   - onOpen: What a tap on the card does: open the file.
    ///   - onStartTransfer: What the control's download, or send, does.
    ///   - onCancelTransfer: What the control's stop does.
    ///   - onRetryTransfer: What the control's try again does.
    public init(
        _ name: String,
        detail: Text? = nil,
        systemImage: String = "doc",
        transfer: TransferState = .complete,
        direction: TransferOverlay.Direction = .download,
        onOpen: @escaping () -> Void,
        onStartTransfer: @escaping () -> Void = {},
        onCancelTransfer: @escaping () -> Void = {},
        onRetryTransfer: @escaping () -> Void = {}
    ) {
        self.name = name
        self.detail = detail
        self.systemImage = systemImage
        self.transfer = transfer
        self.direction = direction
        self.onOpen = onOpen
        self.onStartTransfer = onStartTransfer
        self.onCancelTransfer = onCancelTransfer
        self.onRetryTransfer = onRetryTransfer
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The card.
    public var body: some View {
        let spacing = FileCardSpacing(theme.components.fileCard, in: theme).spacing
        let open = { FileCardLook.open(events: FileCardEvents(log: log), onOpen: onOpen) }
        // The control keeps the space before it, so it takes no room once it draws nothing.
        HStack(spacing: 0) {
            Button(action: open) {
                file(spacing: spacing)
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
            .viewAccessibility(FileCardLook.accessibility(name: name, detail: detail)) { (_: FileCardLook.Action) in
                open()
            }
            // Always in place, though it draws nothing once the file is on the device: it hears the transfer
            // complete, which it writes, and announces where a person acted on it.
            TransferOverlay(
                transfer,
                direction: direction,
                onStart: onStartTransfer,
                onCancel: onCancelTransfer,
                onRetry: onRetryTransfer
            )
            .drawn(on: .card(spacing: spacing))
        }
    }

    /// The symbol, the name and the line about the file.
    private func file(spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            Icon(systemImage: systemImage, coloring: .accent, textStyle: .title2)
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                Text(verbatim: name)
                    .textRole(.headline)
                    .lineLimit(2)
                    .truncationMode(.middle)
                if let detail {
                    detail
                        .textRole(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .textMarkRoom(.vertical)
        .frame(minHeight: theme.density.minimumRowHeight)
        .contentShape(.rect)
    }
}

#Preview("File card") {
    let nothing = {}
    ThemesPreview {
        VStack(spacing: 16) {
            FileCard(
                "Lease agreement.pdf",
                detail: Text(verbatim: "PDF · 12 pages · 2.4 MB"),
                systemImage: "doc.richtext",
                transfer: .notStarted(byteCount: 2_400_000),
                onOpen: nothing
            )
            FileCard(
                "Budget 2026.xlsx",
                detail: Text(verbatim: "Spreadsheet · 840 KB"),
                systemImage: "tablecells",
                transfer: .transferring(progress: 0.4),
                direction: .upload,
                onOpen: nothing
            )
            FileCard("Notes.txt", detail: Text(verbatim: "Text · 2 KB"), onOpen: nothing)
        }
        .frame(width: 320)
    }
}
