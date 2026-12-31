@testable import NamusKitMesh
import NamusKitTesting
import Testing

/// How the mesh hands its messages to every stream made for them.
@Suite(.timeLimit(.minutes(1)))
struct FanOutTests {
    @Test func aReaderCanStopWhileAValueIsHandedToIt() async {
        let fanOut = FanOut<Int>(bufferingNewest: 8)
        #expect(await readerStops(reading: fanOut.makeStream()) { fanOut.yield(1) })
    }
}
