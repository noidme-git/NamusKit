import NamusKitUI
import SwiftUI

/// A conversation's info: the person's or group's picture and name, a person's number to copy or a group's size, a
/// voice and a video call, their own line or what the group is for, a switch that mutes the conversation, a group's
/// members with its admins marked, and Block, Unblock or Exit Group last. Block and Exit Group ask first; Unblock
/// doesn't. A blocked person can't be called, and their info offers Unblock; a group the person left can't be called,
/// and offers nothing more.
///
/// It fills the info template with an ``Avatar`` with its `photo(_:)`, a ``CopyableText``, ``ActionTile``s,
/// `Section`s of rows and ``ListRow``s, a destructive button, and an ``EmptyState`` for a failure.
struct InfoPage: View {
    @State private var info: ChatInfo
    /// The call the person started from the info; nil while they haven't.
    @State private var call: StartedCall?

    @Environment(\.dismiss) private var dismiss

    /// The info in `state`. The state sets the page up once, as it opens; the shell draws a state it switches to
    /// afresh, with `.id(state)`.
    init(state: InfoState) {
        _info = State(initialValue: ChatInfo(state))
    }

    /// The info of the conversation with `subject`, as its conversation or the calls list opens it, offering no call
    /// where `isInCall`, as a conversation holding its call opens it. The values seed the page once, as it opens: from
    /// then on the page keeps the info, and later values are never read; a parent whose call ends opens the info
    /// afresh.
    init(subject: SampleChatSubject, isInCall: Bool = false) {
        _info = State(initialValue: ChatInfo(subject: subject, isInCall: isInCall))
    }

    var body: some View {
        InfoTemplate(info.title, subtitle: info.subtitle.map { Text(verbatim: $0) }, phase: info.phase) {
            sections
        } photo: {
            Avatar(info.title, colorSeed: info.subject.id, size: .extraLarge)
                .photo(info.photo)
        } identifier: {
            if let number = info.identifier {
                CopyableText(number, label: Text(verbatim: "Phone number"))
            }
        } actions: {
            ActionTile(Text(verbatim: "Audio"), systemImage: "phone.fill") { call = .voice }
                .disabled(!info.canCall)
            ActionTile(Text(verbatim: "Video"), systemImage: "video.fill") { call = .video }
                .disabled(!info.canCall)
        } destructive: {
            if let title = info.destructiveTitle {
                Button(title, role: info.asksFirst ? .destructive : nil) {
                    info.pressDestructive()
                }
            }
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load this info"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                info.reload()
            }
        }
        .navigationDestination(item: $call) { call in
            CallPage(calling: info.subject, hasVideo: call == .video)
        }
        .confirmationDialog(Text(verbatim: question), isPresented: isConfirming, titleVisibility: .visible) {
            Button(String(info.subject.isGroup ? "Exit Group" : "Block"), role: .destructive) {
                confirm()
            }
            Button(String("Cancel"), role: .cancel) { info.cancelConfirming() }
        } message: {
            Text(verbatim: warning)
        }
    }

    /// What the person or group says about itself, the switch that mutes the conversation, and a group's members.
    @ViewBuilder
    private var sections: some View {
        Section {
            Text(verbatim: info.about)
        } header: {
            Text(verbatim: "About")
        } footer: {
            if info.isBlocked {
                Text(verbatim: "You blocked this contact. They can't call you or send you messages.")
            }
        }
        Section {
            Toggle(String("Mute notifications"), isOn: $info.isMuted)
        }
        if !info.members.isEmpty {
            Section {
                ForEach(info.members) { member in
                    ListRow(String(member.name), subtitle: member.about.map { Text(verbatim: $0) }) {
                        Avatar(member.name, colorSeed: member.id, size: .small)
                            .photo(member.photo)
                    } trailing: {
                        if member.isAdmin {
                            Text(verbatim: "Group admin")
                        }
                    }
                }
            } header: {
                Text(verbatim: "\(info.members.count) members")
            }
        }
    }

    /// Whether the destructive button is asking first, as the info keeps it: the question closing any way keeps
    /// things as they are.
    private var isConfirming: Binding<Bool> {
        Binding { info.isConfirming } set: { isAsking in
            if !isAsking, info.isConfirming {
                info.cancelConfirming()
            }
        }
    }

    /// What the destructive button asks.
    private var question: String {
        info.subject.isGroup ? "Exit \(info.title)?" : "Block \(info.title)?"
    }

    /// What it warns of.
    private var warning: String {
        info.subject.isGroup
            ? "You'll no longer get its messages, and its members will see that you left."
            : "Blocked contacts can't call you or send you messages."
    }

    /// Blocks the person, or leaves the group and goes back.
    private func confirm() {
        info.confirm()
        if info.hasLeft {
            dismiss()
        }
    }
}

#Preview("Info") {
    PagePreview(.info) { (state: InfoState) in
        InfoPage(state: state)
    }
}
