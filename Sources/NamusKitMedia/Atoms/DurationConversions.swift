/// The conversions between `Duration` and the plain numbers AVFoundation and this kit's binary formats use.
extension Duration {
    /// The duration in seconds, with its fraction.
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    /// The duration in whole milliseconds, rounded to the nearest; zero for a negative one.
    var wholeMilliseconds: UInt64 {
        let (seconds, attoseconds) = components
        guard seconds >= 0 else { return 0 }
        let milliseconds = (Double(attoseconds) / 1e15).rounded()
        return UInt64(seconds) * 1000 + UInt64(max(0, milliseconds))
    }
}
