/// The width and height of a picture in pixels, as it's shown: upright, after any rotation its file asks for.
public struct PixelSize: Sendable, Hashable, CustomStringConvertible {
    /// How many pixels across.
    public var width: Int
    /// How many pixels down.
    public var height: Int

    /// Creates a size of `width` by `height` pixels.
    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    /// The longer of the two sides.
    public var longerSide: Int {
        max(width, height)
    }

    /// Whether either side is zero or less, so the size holds no pixels.
    public var isEmpty: Bool {
        width <= 0 || height <= 0
    }

    /// Width over height, or 1 for an empty size.
    public var aspectRatio: Double {
        isEmpty ? 1 : Double(width) / Double(height)
    }

    /// The size scaled down, keeping its shape, so its longer side is at most `maximumDimension`; the size itself
    /// when it already fits. Neither side drops below one pixel.
    ///
    /// - Precondition: `maximumDimension` is larger than zero.
    public func fitting(within maximumDimension: Int) -> PixelSize {
        precondition(maximumDimension > 0, "A maximum dimension must be larger than zero")
        guard !isEmpty, longerSide > maximumDimension else { return self }
        let scale = Double(maximumDimension) / Double(longerSide)
        return PixelSize(
            width: max(1, min(maximumDimension, Int((Double(width) * scale).rounded()))),
            height: max(1, min(maximumDimension, Int((Double(height) * scale).rounded())))
        )
    }

    /// "width×height", such as "1920×1080".
    public var description: String {
        "\(width)×\(height)"
    }
}

/// The largest picture this kit decodes, checked against the size a photo's or video's header claims before any pixel
/// is read.
///
/// A small file can describe a huge picture: a PNG of one colour, 20,000 pixels square, is a few kilobytes but takes
/// gigabytes to decode, and a video's header can claim any frame size. Media from anyone else passes through these
/// limits, so one hostile file can't exhaust memory.
public struct DecodingLimits: Sendable, Hashable {
    /// The longest side decoded, in pixels.
    public var maximumDimension: Int
    /// The most pixels decoded, width times height.
    public var maximumPixelCount: Int

    /// Limits of `maximumDimension` pixels on either side and `maximumPixelCount` pixels in all.
    public init(maximumDimension: Int, maximumPixelCount: Int) {
        self.maximumDimension = maximumDimension
        self.maximumPixelCount = maximumPixelCount
    }

    /// 8,192 pixels on either side and 40 million in all: more than any phone camera takes, less than would strain a
    /// phone's memory.
    public static let standard = DecodingLimits(maximumDimension: 8192, maximumPixelCount: 40_000_000)

    /// Whether an image of `size` may be decoded: neither side empty or past ``maximumDimension``, and no more than
    /// ``maximumPixelCount`` pixels.
    public func allows(_ size: PixelSize) -> Bool {
        guard !size.isEmpty, size.width <= maximumDimension, size.height <= maximumDimension else { return false }
        let (pixels, overflow) = size.width.multipliedReportingOverflow(by: size.height)
        return !overflow && pixels <= maximumPixelCount
    }
}
