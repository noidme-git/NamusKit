import NamusKitCore

/// What a slider writes to the log, under "ui.range-slider": which thumb a person moved, and where its values
/// settled, as quarters of the range, or a step it refused; never a value.
struct RangeSliderEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.range-slider"

    /// Events written to `log`, under the slider's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person moved `thumb`, from `source`.
    func adjusted(_ thumb: RangeSliderThumb, source: InputSource) {
        log.info("adjusted thumb=\(name: thumb) source=\(name: source)")
    }

    /// A person stepped `thumb` towards the upper bound, or the lower, where it can't go further: at the range's
    /// bound, or against the other thumb.
    func stepRefused(_ thumb: RangeSliderThumb, towardsUpper: Bool) {
        if towardsUpper {
            log.warning("atMaximum thumb=\(name: thumb)")
        } else {
            log.warning("atMinimum thumb=\(name: thumb)")
        }
    }

    /// The system cancelled a drag of `thumb`, as it does when an alert or a scroll takes the touch.
    func cancelled(_ thumb: RangeSliderThumb) {
        log.debug("cancelled thumb=\(name: thumb)")
    }

    /// The values settled at `values`: written as the quarter of `scale` each end of a range is in, or the one value
    /// is in.
    func settled(_ values: SliderValues, isRange: Bool, in scale: SliderScale) {
        if isRange {
            log.debug("settled lowerBand=\(scale.band(of: values.lower)) upperBand=\(scale.band(of: values.upper))")
        } else {
            log.debug("settled band=\(scale.band(of: values.upper))")
        }
    }
}
