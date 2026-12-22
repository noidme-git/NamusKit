import Foundation
import NamusKitCalls

// What the screen shows of a call: its status, its people, the second call beside it, and what the control policy
// decides by.
extension CallScreenModel {
    /// The status `call` shows.
    func status(of call: Call) -> CallStatus {
        CallStatus(
            call,
            isRingingRemotely: ringingRemotely.contains(call.id),
            isStillConnecting: isStillConnecting(call.id),
            now: now()
        )
    }

    /// Everyone else on `call`, in order.
    func participants(in call: Call) -> [CallParticipant] {
        let media = participantMedia[call.id] ?? [:]
        let firstMedia = media[call.handle] ?? ParticipantMedia()
        var participants = [participant(
            call.handle,
            summary: directory.summary(of: call.handle, claimedName: call.displayName),
            media: firstMedia,
            isJoined: firstMedia.isJoined || call.connectedDate != nil
        )]
        for handle in addedParticipants[call.id] ?? [] {
            let handleMedia = media[handle] ?? ParticipantMedia()
            participants.append(participant(
                handle,
                summary: directory.summary(of: handle, claimedName: nil),
                media: handleMedia,
                isJoined: handleMedia.isJoined
            ))
        }
        return participants
    }

    private func participant(
        _ handle: CallHandle,
        summary: ParticipantSummary,
        media: ParticipantMedia,
        isJoined: Bool
    ) -> CallParticipant {
        CallParticipant(
            id: handle,
            summary: summary,
            isJoined: isJoined,
            isMuted: media.isMuted,
            video: media.video,
            isSpeaking: media.isSpeaking
        )
    }

    /// The second call beside the one shown, as the screen offers it.
    func waitingCall(for call: Call) -> WaitingCall {
        WaitingCall(
            id: call.id,
            participant: directory.summary(of: call.handle, claimedName: call.displayName),
            status: status(of: call)
        )
    }

    /// What the control policy decides by, for `call`.
    func context(of call: Call) -> CallControlPolicy.Context {
        CallControlPolicy.Context(
            state: call.state,
            hasVideo: call.hasVideo,
            isMuted: call.isMuted,
            audioOutput: audioOutput,
            isCameraOn: cameraCallID == call.id,
            participantCount: 1 + (addedParticipants[call.id]?.count ?? 0),
            ending: CallEnding(call)
        )
    }
}
