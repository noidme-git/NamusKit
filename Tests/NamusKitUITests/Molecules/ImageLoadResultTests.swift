import CoreGraphics
import SwiftUI
import Testing
@testable import NamusKitUI

struct ImageLoadResultTests {
    private static let reference = ImageReference(id: "pattern-paisley")
    private static let pixelSize = CGSize(width: 84, height: 84)

    @Test("The loader is asked for the reference at the pixel size, and what it gives is loaded")
    func loaded() async {
        let loader = ScriptedImageLoader(outcome: .image)
        let result = await ImageLoadResult.load(Self.reference, pixelSize: Self.pixelSize, with: loader)
        guard case .loaded = result else {
            Issue.record("Expected a loaded image, got \(result)")
            return
        }
        let requests = await loader.requests
        #expect(requests == [ScriptedImageLoader.Request(id: "pattern-paisley", pixelSize: Self.pixelSize)])
    }

    @Test("A loader's error is a failure")
    func failed() async {
        let result = await ImageLoadResult.load(
            Self.reference,
            pixelSize: Self.pixelSize,
            with: ScriptedImageLoader(outcome: .failure)
        )
        guard case .failed(let error) = result else {
            Issue.record("Expected a failure, got \(result)")
            return
        }
        #expect(error is ScriptedImageLoader.Failure)
    }

    @Test("A loader that stops for cancellation is a cancelled load, not a failure")
    func cancelled() async {
        let result = await ImageLoadResult.load(
            Self.reference,
            pixelSize: Self.pixelSize,
            with: ScriptedImageLoader(outcome: .cancellation)
        )
        guard case .cancelled = result else {
            Issue.record("Expected a cancelled load, got \(result)")
            return
        }
    }

    @Test("Without a loader, nothing can load")
    func noLoader() async {
        let result = await ImageLoadResult.load(Self.reference, pixelSize: Self.pixelSize, with: nil)
        guard case .noLoader = result else {
            Issue.record("Expected no loader, got \(result)")
            return
        }
    }
}

/// A loader that gives an image, fails or stops for cancellation, as it's told, and keeps what it was asked for.
private actor ScriptedImageLoader: ImageLoader {
    /// What the loader does when asked.
    enum Outcome {
        case image
        case failure
        case cancellation
    }

    /// One request.
    struct Request: Equatable {
        let id: String
        let pixelSize: CGSize
    }

    /// The loader's own error.
    struct Failure: Error {}

    private let outcome: Outcome
    private(set) var requests: [Request] = []

    init(outcome: Outcome) {
        self.outcome = outcome
    }

    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        requests.append(Request(id: reference.id, pixelSize: pixelSize))
        switch outcome {
        case .image: return Image(systemName: "photo")
        case .failure: throw Failure()
        case .cancellation: throw CancellationError()
        }
    }
}
