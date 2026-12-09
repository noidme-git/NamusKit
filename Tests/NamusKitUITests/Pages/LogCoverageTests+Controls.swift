import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// What one of the samples of the controls, layout and overlays writes, as ``duty(of:)`` asks; the gallery draws
    /// these samples with `ControlSampleView`.
    static func controlDuty(of sample: ControlSample) -> Duty {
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
        case .swatch, .swatchDisabled:
            .writes(.swatch)
        case .symbolToggle, .symbolToggleDisabled:
            .writes(.symbolToggle)
        case .capacityGauge:
            .silent(.capacityGauge)
        case .ringGauge:
            .silent(.ringGauge)
        case .digitBox:
            .silent(.digitBox)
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
        SymbolToggle.toggle(.constant(false), events: SymbolToggleEvents(log: log))
        return [
            Written(.debug, "changed isOn=true"),
            Written(.debug, "changed isOn=false"),
            Written(.info, "toggled isOn=true")
        ]
    }

    static func driveSwatch(_ log: Log) -> [Written] {
        // Drawing a colour writes nothing; a pattern's load ends through the seam its task calls.
        _ = Stage(Swatch(.color(.blue), isSelected: true, isAvailable: false).log(log))
        let reference = ImageReference(id: appText, accessibilityLabel: Text(verbatim: appText))
        let events = SwatchEvents(log: log)
        _ = events.finished(.loaded(Image(systemName: "photo")), for: reference)
        _ = events.finished(.failed(UnavailableImage()), for: reference)
        _ = events.finished(.cancelled, for: reference)
        _ = events.finished(.noLoader, for: reference)
        return [
            Written(.debug, "imageLoaded image=<redacted>"),
            Written(.warning, "imageLoadFailed image=<redacted> error=unavailable"),
            Written(.notice, "imageLoaderMissing image=<redacted>")
        ]
    }

    /// A loader's failure whose summary is one word, as an entry's field is.
    private struct UnavailableImage: LoggableError {
        var logDescription: String {
            "unavailable"
        }
    }
}
