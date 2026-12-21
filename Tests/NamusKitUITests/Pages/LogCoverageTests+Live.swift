import NamusKitCore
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

}
