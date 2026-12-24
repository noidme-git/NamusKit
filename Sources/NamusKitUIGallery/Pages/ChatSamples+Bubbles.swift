import NamusKitUI
import SwiftUI

extension ChatSampleView {
    /// A composer with a reply to Anya's message and a draft typed, or, read only, with the reason in its place.
    static func composer(isReadOnly: Bool) -> some View {
        let reason = isReadOnly ? Text(verbatim: "Only admins can send messages") : nil
        let quote = QuoteSummary(
            author: Text(verbatim: author),
            colorSeed: author,
            content: .available(kind: .text, excerpt: Text(verbatim: "See you at the station at five"))
        )
        let nothing = {}
        return Composer(
            Text(verbatim: "Message"),
            text: .constant("On my way"),
            readOnlyReason: reason,
            onAttach: nothing,
            onCamera: nothing
        ) {
            QuoteBar(quote) {}
        } recording: {
        } send: {
            SendButton(mode: .send) {}
        }
        .frame(width: width)
    }
}

extension ChatSampleView {
    /// Anya's message held open: the screen dimmed, the message lifted where it was and its menu under it, Reply, Copy
    /// and Delete. Laid in place on a phone-sized screen, with Reduce Motion so it shows at once, as a drawing off
    /// screen shows it.
    static var heldBubble: some View {
        Bubble(side: .leading, date: moment) {
            Text(verbatim: "See you at the station at five")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 120)
        .frame(maxHeight: .infinity, alignment: .top)
        .previewMenu(isPresented: .constant(true), actions: [
            MenuAction(id: "reply", String("Reply"), systemImage: "arrowshape.turn.up.backward") {},
            MenuAction(id: "copy", String("Copy"), systemImage: "doc.on.doc") {},
            MenuAction(id: "delete", String("Delete"), systemImage: "trash", role: .destructive) {}
        ])
        .environment(\.overScreenPlacement, .inPlace)
        .forcingAccessibility(.reducesMotion)
        .frame(width: width + 60, height: 480)
    }

    /// Anya's forwarded message in a group, quoted by the person's answer; or the person's answer, failed to send.
    static func bubbles(isFailed: Bool) -> some View {
        let quote = QuoteSummary(
            author: Text(verbatim: author),
            colorSeed: author,
            content: .available(kind: .text, excerpt: Text(verbatim: "See you at the station at five"))
        )
        let retry = {}
        return VStack(spacing: 8) {
            if !isFailed {
                Bubble(
                    side: .leading,
                    run: .first,
                    date: moment,
                    sender: BubbleSender(Text(verbatim: author), colorSeed: author),
                    forwarding: .once
                ) {
                    Text(verbatim: "See you at the station at five")
                }
            }
            Bubble(
                side: .trailing,
                date: moment,
                status: isFailed ? .failed : .read,
                quote: quote,
                onRetry: isFailed ? retry : nil
            ) {
                Text(verbatim: "On my way")
            }
        }
        .frame(width: width)
    }
}
