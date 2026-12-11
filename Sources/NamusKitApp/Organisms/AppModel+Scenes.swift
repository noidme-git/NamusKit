import Foundation
import NamusKitCore

extension AppModel {
    /// Records a scene's activity, and tells the running modules when the app's activity changes with it.
    ///
    /// The app's activity is the most active of its open scenes, so a second window going to the background changes
    /// nothing while the first is active. Modules hear each change once, in start-up order and in the order the
    /// changes came, each within its time limit; returns when they have. An ``AppRoot`` calls this for its scene.
    ///
    /// - Parameters:
    ///   - activity: The scene's activity now.
    ///   - scene: An identifier the scene keeps for its life.
    ///   - role: What the scene is for, for the log.
    public func setActivity(_ activity: SceneActivity, ofScene scene: UUID, role: SceneRole = .main) async {
        scenes[scene] = activity
        sceneLog.debug("a \(public: role) scene is \(public: activity)")
        await updateSceneActivity()
    }

    /// Forgets a scene that closed, and tells the running modules when the app's activity changes without it.
    public func removeScene(_ scene: UUID) async {
        guard scenes.removeValue(forKey: scene) != nil else { return }
        sceneLog.debug("a scene closed, \(scenes.count) open")
        await updateSceneActivity()
    }

    /// Works out the app's activity from its scenes, and delivers a change after the deliveries before it.
    private func updateSceneActivity() async {
        let activity = scenes.values.max() ?? .background
        guard activity != sceneActivity else { return }
        sceneActivity = activity
        sceneLog.info("the app is \(public: activity)")
        let previous = sceneDelivery
        let delivery = Task {
            await previous?.value
            await self.deliver(activity)
        }
        sceneDelivery = delivery
        await delivery.value
    }

    /// Tells each running module, in start-up order, that the app's activity is now `activity`.
    private func deliver(_ activity: SceneActivity) async {
        for id in started where statuses[id]?.isStarted == true {
            guard let module = modules[id] else { continue }
            let outcome = await timeLimit.run(within: timeouts.sceneChange) {
                await module.sceneActivityChanged(to: activity)
            }
            switch outcome {
            case .finished, .threw:
                sceneLog.debug("told \(public: id) the app is \(public: activity)")
            case .timedOut:
                sceneLog.warning("\(public: id) took longer than \(timeouts.sceneChange) over \(public: activity)")
            case .cancelled:
                sceneLog.warning("telling \(public: id) the app is \(public: activity) was cancelled")
            }
        }
    }
}
