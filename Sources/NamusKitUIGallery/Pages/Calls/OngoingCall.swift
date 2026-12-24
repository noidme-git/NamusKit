import Foundation
import NamusKitUI
import SwiftUI

/// The states a call is shown in: ringing here; ringing the other person; connected by voice; one to one with video; a
/// group of four; reconnecting; with the other person's video paused for a weak link; made small, a bar over the
/// conversation it was started from; and over.
enum CallPageState: PageState {
    case incoming
    case ringing
    case connectedVoice
    case video
    case group
    case reconnecting
    case videoPaused
    case minimized
    case ended

    static let gallery = CallPageState.connectedVoice
}

/// A call the person starts from a conversation's info: voice, or video.
enum StartedCall: Hashable {
    case voice
    case video
}

/// A call as its screen keeps it: who it's with, where it is, when it connected and ended, the person's microphone,
/// speaker and camera, and whether it's made small. A value its owner keeps, the conversation it was started from or
/// the page it stands alone on; every control goes through ``press(_:at:)``, and the controls, the status and the
/// notice are worked out from it.
struct OngoingCall: Equatable {
    /// One person on a call, as their tile shows them.
    struct Participant: Identifiable, Equatable {
        /// Who they are.
        let id: String
        /// Their name.
        let name: String
        /// Their photo, for their tile while their video is off.
        var photo: ImageReference?
        /// Their video: on, off, or paused for a weak link.
        var video = ParticipantVideo.off
        /// Whether their microphone is off.
        var isMuted = false
        /// Whether they're speaking.
        var isSpeaking = false
    }

    /// How long a call with video waits, untouched, before its controls fade: as long as the kit's call controls wait.
    static let chromeWait = Duration.seconds(5)

    /// Who the call is with: a person, or a group.
    let subject: SampleChatSubject
    /// The other people on it, in the order they joined.
    private(set) var others: [Participant]
    /// Where the call is.
    private(set) var phase = CallPhase.outgoing
    /// When it connected; nil before it did.
    private(set) var connectedSince: Date?
    /// When it ended; nil while it goes on.
    private(set) var endedAt: Date?
    /// Whether the person's microphone is off.
    private(set) var isMuted = false
    /// Whether the sound plays on the speaker.
    private(set) var isSpeakerOn = false
    /// Whether the person's camera is on.
    private(set) var isCameraOn: Bool
    /// Whether the person's camera is the one on the back.
    private(set) var usesBackCamera = false
    /// Whether the person closed the screen after the call.
    private(set) var isClosed = false
    /// Whether the call is made small, a bar over the rest of the app.
    var isMinimized = false

    /// A call the person makes to `subject`, ringing everyone in a group, with their camera on where `hasVideo`.
    init(calling subject: SampleChatSubject, hasVideo: Bool) {
        self.subject = subject
        isCameraOn = hasVideo
        others = switch subject {
        case .person(let contact): [Participant(id: contact.id, name: contact.title, photo: contact.photo)]
        case .group(let group):
            group.members.map(SampleChats.contact).map { Participant(id: $0.id, name: $0.title, photo: $0.photo) }
        }
    }

    /// The call in `state`, at `now`.
    init(_ state: CallPageState, now: Date) {
        let video = state == .video || state == .videoPaused
        self.init(calling: Self.subject(for: state), hasVideo: video)
        phase = .connected
        connectedSince = now.addingTimeInterval(video ? -95 : -272)
        switch state {
        case .incoming:
            phase = .incoming
            connectedSince = nil
        case .ringing:
            phase = .outgoing
            connectedSince = nil
        case .video, .videoPaused:
            others[0].video = state == .video ? .on : .paused
        case .group:
            others = Array(others.prefix(3))
            others[0].isMuted = true
            others[1].isSpeaking = true
            others[2].video = .on
        case .reconnecting:
            phase = .reconnecting
        case .minimized:
            isMinimized = true
        case .ended:
            phase = .ended
            endedAt = now
        case .connectedVoice:
            break
        }
    }

    /// Who a state's call is with: the featured person, a friend it rings, a friend on video, or the walking group.
    private static func subject(for state: CallPageState) -> SampleChatSubject {
        switch state {
        case .ringing: .person(SampleChats.contact("c102"))
        case .video, .videoPaused: .person(SampleChats.contact("c103"))
        case .group: .group(SampleChats.group("g201"))
        case .incoming, .connectedVoice, .reconnecting, .minimized, .ended: .person(SampleChats.featured)
        }
    }

    /// The person's or the group's name.
    var title: String {
        subject.title
    }

    /// The person, last among the tiles.
    var you: Participant {
        Participant(id: "you", name: "You", video: isCameraOn ? .on : .off, isMuted: isMuted)
    }

    /// Whether anyone's video shows, the person's own or another's.
    var hasVideo: Bool {
        isCameraOn || others.contains { $0.video != .off }
    }

    /// Whether the call shows everyone's tiles, as with video or in a group, rather than one header.
    var showsStage: Bool {
        hasVideo || subject.isGroup
    }

    /// The controls the call offers now: Decline and Accept while it rings here; Close and Call Again once it's over;
    /// otherwise the speaker, or the flip of a camera that's on, the camera, the microphone and End.
    var controls: [CallControls.Item] {
        switch phase {
        case .incoming:
            return [CallControls.Item(.decline), CallControls.Item(.answer)]
        case .ended:
            return [CallControls.Item(.close), CallControls.Item(.callAgain)]
        case .outgoing, .connecting, .connected, .reconnecting, .onHold:
            let sound = isCameraOn ? CallControls.Item(.flipCamera) : CallControls.Item(.speaker, isOn: isSpeakerOn)
            return [
                sound,
                CallControls.Item(.camera, isOn: isCameraOn),
                CallControls.Item(.mute, isOn: isMuted),
                CallControls.Item(.end)
            ]
        }
    }

    /// How the call goes, in the header's words; nil once it's connected, when its time runs instead.
    var status: String? {
        switch phase {
        case .incoming: hasVideo ? "Incoming video call" : "Incoming voice call"
        case .outgoing: "Ringing…"
        case .connecting: "Connecting…"
        case .reconnecting: "Reconnecting…"
        case .onHold: "On hold"
        case .ended: "Call ended"
        case .connected: nil
        }
    }

    /// A note over the call while the link is weak; nil while it's fine.
    var notice: String? {
        phase == .reconnecting || others.contains { $0.video == .paused } ? "Poor connection" : nil
    }

    /// Whether the call goes on: from ringing until it ends.
    var isLive: Bool {
        phase != .ended
    }

    /// Whether the person may make the call small: while it goes on, past ringing here, and while it's full size. A
    /// screen offers it only where a conversation holds the call and shows its bar.
    var canMinimize: Bool {
        !isMinimized && phase != .incoming && phase != .ended
    }

    /// Whether the call's screen shows: while it's full size, until the person closes it once it's over.
    var showsScreen: Bool {
        !isMinimized && !isClosed
    }

    /// The person left the call's screen another way than its controls, as Back does: a call that goes on is made
    /// small, so leaving never ends it; one that's over is closed.
    mutating func leave() {
        if isLive {
            isMinimized = true
        } else {
            isClosed = true
        }
    }

    /// Does what `control` asks, at `date`: Accept connects; Decline and End end the call and make it full again;
    /// Call Again rings again; Close closes; the toggles turn over.
    mutating func press(_ control: CallControls.Control, at date: Date) {
        switch control {
        case .answer:
            phase = .connected
            connectedSince = date
        case .decline, .end:
            phase = .ended
            endedAt = date
            isMinimized = false
        case .callAgain:
            phase = .outgoing
            connectedSince = nil
            endedAt = nil
        case .close: isClosed = true
        case .mute: isMuted.toggle()
        case .speaker: isSpeakerOn.toggle()
        case .camera: isCameraOn.toggle()
        case .flipCamera: usesBackCamera.toggle()
        case .addParticipant:
            // Not offered: adding people takes a picker of contacts, a page of its own.
            break
        }
    }
}
