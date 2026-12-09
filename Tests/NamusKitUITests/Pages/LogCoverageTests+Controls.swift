import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// What one of the samples of the controls, layout and overlays writes, as ``duty(of:)`` asks; the gallery draws
    /// these samples with `ControlSampleView`.
    static func controlDuty(of sample: ControlSample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .legibilityScrim:
            .silent(.legibilityScrim)
        case .concealed, .concealedText:
            .writes(.concealed)
        case .flowStack, .flowStackCentered:
            .silent(.flowStack)
        case .sliderThumb:
            .silent(.sliderThumb)
        case .sliderTrack, .slider:
            .silent(.sliderTrack)
        case .swatch, .swatchDisabled, .swatchPattern:
            .writes(.swatch)
        case .symbolToggle, .symbolToggleDisabled:
            .writes(.symbolToggle)
        case .capacityGauge:
            .silent(.capacityGauge)
        case .ringGauge:
            .silent(.ringGauge)
        case .digitBox:
            .silent(.digitBox)
        case .segmentedRing, .segmentedRingDifferentiated:
            .silent(.segmentedRing)
        case .ringProgress, .ringProgressIndeterminate, .ringProgressDisabled:
            .silent(.ringProgress)
        case .selectionMarkToggle, .selectionMarkToggleDisabled:
            .writes(.selectionMarkToggle)
        }
    }
}

extension LogCoverageTests {
    // MARK: - Driving the controls, layout and overlays, as ``drive(_:into:)`` asks

    static func driveConcealed(_ log: Log) -> [Written] {
        func concealed(_ isConcealed: Bool) -> some View {
            Text(verbatim: appText)
                .concealed(isConcealed, label: Text(verbatim: appText))
                .log(log)
        }
        let stage = Stage(concealed(true))
        stage.show(concealed(false))
        stage.show(concealed(true))
        return [
            Written(.debug, "concealment from=concealed to=shown"),
            Written(.debug, "concealment from=shown to=concealed")
        ]
    }

    static func driveSymbolToggle(_ log: Log) -> [Written] {
        func toggle(isOn: Bool) -> some View {
            Toggle(isOn: .constant(isOn)) { Text(verbatim: appText) }
                .toggleStyle(.symbol(appText))
                .log(log)
        }
        let stage = Stage(toggle(isOn: false))
        stage.show(toggle(isOn: true))
        stage.show(toggle(isOn: false))
        ToggleEvents(log: log, component: .symbolToggle).toggle(.constant(false))
        return [
            Written(.debug, "changed isOn=true"),
            Written(.debug, "changed isOn=false"),
            Written(.info, "toggled isOn=true")
        ]
    }

    static func driveSelectionMarkToggle(_ log: Log) -> [Written] {
        func toggle(isOn: Bool) -> some View {
            Toggle(isOn: .constant(isOn)) { Text(verbatim: appText) }
                .toggleStyle(.selectionMark)
                .log(log)
        }
        let stage = Stage(toggle(isOn: false))
        stage.show(toggle(isOn: true))
        stage.show(toggle(isOn: false))
        ToggleEvents(log: log, component: .selectionMarkToggle).toggle(.constant(true))
        return [
            Written(.debug, "changed isOn=true"),
            Written(.debug, "changed isOn=false"),
            Written(.info, "toggled isOn=false")
        ]
    }

    static func driveSwatch(_ log: Log) -> [Written] {
        // Drawing a colour writes nothing; a pattern's load ends through the seam its task calls.
        _ = Stage(Swatch(.color(.blue), isSelected: true, isAvailable: false).log(log))
        let events = SwatchEvents(log: log)
        _ = events.finished(.loaded(Image(systemName: "photo")))
        _ = events.finished(.failed(UnavailableImage()))
        _ = events.finished(.cancelled)
        _ = events.finished(.noLoader)
        return [
            Written(.debug, "imageLoaded"),
            Written(.warning, "imageLoadFailed error=unavailable"),
            Written(.notice, "imageLoaderMissing")
        ]
    }

    /// A loader's failure whose summary is one word, as an entry's field is.
    private struct UnavailableImage: LoggableError {
        var logDescription: String {
            "unavailable"
        }
    }
}
