import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The device's own settings that say whether a video may play by itself, besides those SwiftUI hands down: Auto-Play
/// Video Previews, and Low Power Mode. The system's, read again each time either changes, or fixed for a test or a
/// preview. `autoplaysWhenVisible(_:)` reads them.
struct AutoplayDeviceSettings: Sendable {
    /// Whether the device lets a video play by itself now: Auto-Play Video Previews on, and Low Power Mode off.
    let allows: @MainActor @Sendable () -> Bool
    /// A sign each time one of the settings may have changed, from the moment it's made until the reader stops
    /// reading; none for fixed settings, which never change.
    let changes: @Sendable () -> AsyncStream<Void>

    /// The device's settings. The Mac has no Auto-Play Video Previews setting, so there only Low Power Mode holds a
    /// video.
    static let system = AutoplayDeviceSettings(
        allows: {
            #if os(iOS)
            UIAccessibility.isVideoAutoplayEnabled && !ProcessInfo.processInfo.isLowPowerModeEnabled
            #else
            !ProcessInfo.processInfo.isLowPowerModeEnabled
            #endif
        },
        changes: {
            AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
                // Each observer is added before the stream is handed out, so no change is missed.
                let observers = SettingObservers(
                    changeNotices.map { name in
                        NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                            continuation.yield()
                        }
                    }
                )
                continuation.onTermination = { _ in
                    Task {
                        await observers.remove()
                    }
                }
            }
        }
    )

    /// The notices the system posts as the settings change.
    private static var changeNotices: [Notification.Name] {
        #if os(iOS)
        [UIAccessibility.videoAutoplayStatusDidChangeNotification, .NSProcessInfoPowerStateDidChange]
        #else
        [.NSProcessInfoPowerStateDidChange]
        #endif
    }

    /// Settings fixed to `allows`, for a test or a preview: they never change.
    static func fixed(allowing allows: Bool) -> AutoplayDeviceSettings {
        AutoplayDeviceSettings(allows: { allows }, changes: { AsyncStream { $0.finish() } })
    }
}

/// The observers a stream of the system's settings added, taken away together once its reader stops reading.
private actor SettingObservers {
    private let tokens: [any NSObjectProtocol]

    /// Keeps `tokens`, the observers' tokens, until they're taken away.
    init(_ tokens: sending [any NSObjectProtocol]) {
        self.tokens = tokens
    }

    /// Takes the observers away.
    func remove() {
        for token in tokens {
            NotificationCenter.default.removeObserver(token)
        }
    }
}

extension EnvironmentValues {
    /// The device's settings autoplay follows below: the system's, unless a test or a preview fixes them.
    @Entry var autoplayDeviceSettings = AutoplayDeviceSettings.system
}
