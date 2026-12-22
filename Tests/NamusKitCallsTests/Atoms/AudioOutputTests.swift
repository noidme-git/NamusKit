import Foundation
import NamusKitCalls
import Testing

@Suite("Where a call's sound plays", .timeLimit(.minutes(1)))
struct AudioOutputTests {
    @Test("A report lists each output once, where the sound plays among them")
    func reportListsEachOnce() {
        let outputs = AudioOutputs(current: .bluetooth, available: [.receiver, .speaker, .receiver])
        #expect(outputs.available == [.receiver, .speaker, .bluetooth])
        let listed = AudioOutputs(current: .speaker, available: [.headphones, .speaker])
        #expect(listed.available == [.headphones, .speaker])
    }

    @Test("Only the devices a person connects are external")
    func external() {
        #expect(AudioOutput.allCases.filter(\.isExternal) == [.headphones, .bluetooth, .car])
    }

    @Test("A media service without video or group calls says the camera and adding people are unsupported")
    func unsupportedByDefault() async {
        let service = SoundOnlyService()
        let call = Call(id: UUID(), direction: .outgoing, handle: CallHandle("someone"))
        await #expect(throws: CallError.unsupported) { try await service.setCameraOn(true, for: call) }
        await #expect(throws: CallError.unsupported) { try await service.selectCamera(.back) }
        await #expect(throws: CallError.unsupported) {
            try await service.addParticipant(CallHandle("someone else"), to: call)
        }
    }
}

/// A media service with only its requirements: the sound, and nothing of video or group calls.
private struct SoundOnlyService: CallMediaService {
    func audioOutputs() async -> AsyncStream<AudioOutputs> {
        AsyncStream { $0.finish() }
    }

    func selectAudioOutput(_ output: AudioOutput) async throws {}
}
