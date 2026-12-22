import Foundation
import NamusKitCore
import Synchronization

extension AppModel {
    /// Records a scene's activity, and tells the running modules when the app's activity changes with it.
    ///
    /// The app's activity is the most active of its open scenes, so a second window going to the background changes
    /// nothing while the first is active. The change is recorded at once, in the order the calls come, and delivered
    /// after the changes before it: every running module hears it at the same time, and the whole delivery has
    /// ``ModuleTimeouts/sceneChange`` to end, however many modules there are. While the app stops, a change is
    /// recorded but not delivered: the modules are stopping. An ``AppRoot`` calls this for its scene.
    ///
    /// - Parameters:
    ///   - activity: The scene's activity now.
    ///   - scene: An identifier the scene keeps for its life.
    ///   - role: What the scene is for, for the log.
    public func setActivity(_ activity: SceneActivity, ofScene scene: UUID, role: SceneRole = .main) {
        scenes[scene] = activity
        sceneLog.debug("a \(public: role) scene is \(public: activity)")
        updateSceneActivity()
    }

    /// Forgets a scene that closed, and tells the running modules when the app's activity changes without it.
    public func removeScene(_ scene: UUID) {
        guard scenes.removeValue(forKey: scene) != nil else { return }
        sceneLog.debug("a scene closed, \(scenes.count) open")
        updateSceneActivity()
    }

    /// Returns once the running modules have heard every activity change recorded so far, or their time ran out.
    func activityDeliveries() async {
        await sceneDelivery?.value
    }

    /// Works out the app's activity from its scenes, and delivers a change after the deliveries before it, unless the
    /// app is stopping.
    private func updateSceneActivity() {
        let activity = scenes.values.max() ?? .background
        guard activity != sceneActivity else { return }
        sceneActivity = activity
        sceneLog.info("the app is \(public: activity)")
        guard phase != .stopping else {
            sceneLog.debug("not telling the modules the app is \(public: activity): they're stopping")
            return
        }
        deliverActivityChange(activity)
    }

    /// Delivers `activity`, after the deliveries already on their way, to the running modules that haven't heard it.
    ///
    /// - Returns: The delivery, for a caller that waits for it.
    @discardableResult
    func deliverActivityChange(_ activity: SceneActivity) -> Task<Void, Never> {
        let previous = sceneDelivery
        let delivery = Task {
            await previous?.value
            await self.deliver(activity)
        }
        sceneDelivery = delivery
        return delivery
    }

    /// Tells every running module that hasn't heard it that the app's activity is now `activity`, all at once, and
    /// waits until they've taken it in or the time limit for the whole delivery has passed.
    private func deliver(_ activity: SceneActivity) async {
        let targets = started.filter { id in statuses[id]?.isStarted == true && toldActivity[id] != activity }
        let modules = targets.compactMap { self.modules[$0] }
        guard !modules.isEmpty else { return }
        for id in targets {
            toldActivity[id] = activity
        }
        let told = HeardModules()
        var ending: Deadline.Ending?
        do throws(Deadline.Ending) {
            try await Deadline.run(
                within: timeouts.sceneChange,
                on: stopwatch,
                orThrow: { $0 },
                { () async throws(Deadline.Ending) in
                    await withTaskGroup(of: Void.self) { group in
                        for module in modules {
                            group.addTask {
                                await module.sceneActivityChanged(to: activity)
                                told.insert(module.id)
                            }
                        }
                    }
                }
            )
        } catch {
            ending = error
        }
        let heard = told.modules
        for id in targets {
            if heard.contains(id) {
                sceneLog.debug("told \(public: id) the app is \(public: activity)")
                continue
            }
            switch ending {
            case .cancelled?:
                sceneLog.warning("telling \(public: id) the app is \(public: activity) was cancelled")
            case .timedOut?, nil:
                sceneLog.warning("\(public: id) took longer than \(timeouts.sceneChange) over \(public: activity)")
            }
        }
    }
}

/// The modules that have taken in an activity change, as each one does.
private final class HeardModules: Sendable {
    private let state = Mutex<Set<ModuleID>>([])

    func insert(_ module: ModuleID) {
        state.withLock { _ = $0.insert(module) }
    }

    var modules: Set<ModuleID> {
        state.withLock { $0 }
    }
}
