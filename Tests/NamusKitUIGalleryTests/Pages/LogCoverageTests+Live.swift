import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a ``CameraTemplate`` scanning, then trying on, then with a camera the person said no to, then with 12
    /// results showing, then gone.
    static func driveCameraTemplate(_ log: Log) -> [Written] {
        func camera(
            _ mode: CameraMode,
            permission: PermissionStatus = .authorized,
            results: Int? = nil,
            isShown: Bool = true
        ) -> some View {
            Shown(isShown: isShown) {
                CameraTemplate(
                    mode: mode,
                    permission: permission,
                    resultCount: results ?? 0,
                    isShowingResults: .constant(results != nil)
                ) {
                    Text(verbatim: appText)
                } controls: {
                    Text(verbatim: appText)
                } results: {
                    Text(verbatim: appText)
                } unavailable: {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(camera(.scan))
        stage.show(camera(.tryOn))
        stage.show(camera(.tryOn, permission: .denied))
        stage.show(camera(.tryOn, results: 12))
        stage.show(camera(.tryOn, results: 12, isShown: false))
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "modeShown mode=scan"),
            Written(.notice, "modeShown mode=tryOn"),
            Written(.warning, "cameraUnavailable permission=denied"),
            Written(.debug, "results band=many"),
            Written(.notice, "disappeared")
        ]
    }

    /// Draws a ``LiveStreamTemplate`` before it starts, with a reminder turned on, then live, with its product opened,
    /// then ended, then gone.
    static func driveLiveStreamTemplate(_ log: Log) -> [Written] {
        func stream(_ phase: StreamPhase, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                LiveStreamTemplate(phase: phase) {
                    Text(verbatim: appText)
                } header: {
                    Text(verbatim: appText)
                } chat: {
                    Text(verbatim: appText)
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let proxy = LiveStreamProxy(events: LiveStreamTemplateEvents(log: log))
        let stage = Stage(stream(.upcoming))
        proxy.reminder(isOn: .constant(false)).wrappedValue = true
        stage.show(stream(.live))
        proxy.openPinned {}
        stage.show(stream(.ended))
        stage.show(stream(.ended, isShown: false))
        return [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "streamShown phase=upcoming"),
            Written(.info, "reminderToggled isOn=true"),
            Written(.notice, "streamShown phase=live"),
            Written(.info, "pinnedOpened"),
            Written(.notice, "streamShown phase=ended"),
            Written(.notice, "disappeared")
        ]
    }
}
