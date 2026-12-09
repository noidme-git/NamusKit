import Foundation

/// Something the person asked of a call that didn't happen, for the screen to tell them: a call that couldn't start,
/// a camera that wouldn't turn on, someone who couldn't be added.
///
/// A ``CallScreenModel`` keeps its latest failure in ``CallScreenModel/failure`` until the screen dismisses it. The
/// error says why: a ``CallScreenError`` when the model turned the action down itself; otherwise what the `CallCenter`
/// or the app's ``CallMediaControls`` threw, such as NamusKitCalls' `CallError.busy`. Its description may hold details
/// that aren't for the person to read; word the message from the operation and the error's case.
///
/// A tap that comes too late, such as answering a call whose caller hung up a moment before, isn't a failure: the
/// screen already shows how the call ended.
public struct CallScreenFailure: Sendable, Identifiable, Equatable {
    /// What didn't happen.
    public enum Operation: Sendable, Hashable, CaseIterable {
        /// Starting a call.
        case startCall
        /// Answering a call.
        case answer
        /// Declining a call.
        case decline
        /// Ending a call.
        case end
        /// Muting or unmuting the microphone.
        case mute
        /// Moving the sound to another route, the speaker included.
        case audioRoute
        /// Turning the camera on or off.
        case camera
        /// Switching cameras.
        case flipCamera
        /// Adding someone to the call.
        case addParticipant
        /// Swapping to the call on hold.
        case swapCalls
    }

    /// The failure's identifier, new for each failure, so the same failure twice shows twice.
    public let id: UUID
    /// What didn't happen.
    public let operation: Operation
    /// Why.
    public let error: any Error

    /// Creates a failure with a new identifier, as the model does, or for a preview of the screen that tells it.
    ///
    /// ```swift
    /// CallScreenFailure(operation: .startCall, error: CallError.busy)
    /// ```
    public init(operation: Operation, error: any Error) {
        id = UUID()
        self.operation = operation
        self.error = error
    }

    /// Whether two values are the same failure.
    public static func == (lhs: CallScreenFailure, rhs: CallScreenFailure) -> Bool {
        lhs.id == rhs.id && lhs.operation == rhs.operation
    }
}

extension CallScreenFailure.Operation {
    /// What the person tried, for logs: "answer", "turn the camera on or off".
    var logName: String {
        switch self {
        case .startCall: "start a call"
        case .answer: "answer"
        case .decline: "decline"
        case .end: "end"
        case .mute: "mute or unmute"
        case .audioRoute: "move the sound"
        case .camera: "turn the camera on or off"
        case .flipCamera: "flip the camera"
        case .addParticipant: "add someone"
        case .swapCalls: "swap calls"
        }
    }
}
