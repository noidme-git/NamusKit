import Foundation
import NamusKitCore
import NamusKitUI
import Observation

/// The model behind an app's onboarding: which step shows, the permission each permission step asks for, and the
/// person's progress, saved after every step so they come back to where they left.
///
/// The kit has no views: each step is a screen of the app's, made of NamusKitUI's components, over this model. The
/// model follows its ``policy`` and Apple's rules for asking for permission:
///
/// - **Explain, then ask.** A permission step's screen says why the app wants the permission, and its one button calls
///   ``requestPermission()``, which shows the system's prompt.
/// - **Never block.** The person may skip any permission step, and a refusal moves the flow on, or, as the policy says,
///   shows the way to Settings with a Continue button. Nothing stops the person from reaching the app.
/// - **Never ask again.** A permission already answered, here or anywhere else in the app, has no step: the flow
///   passes over it. After a visit to Settings, ``refreshPermissions()`` reads what changed.
///
/// ```swift
/// struct OnboardingScreen: View {
///     @State private var onboarding: OnboardingModel
///
///     var body: some View {
///         Group {
///             switch onboarding.currentStep {
///             case .welcome?: WelcomePage(onContinue: onboarding.advance)
///             case .permission?: PermissionPage(onboarding: onboarding)
///             case .finish?: FinishPage(onDone: onboarding.advance)
///             default: EmptyView()
///             }
///         }
///         .task { await onboarding.start() }
///         .onChange(of: scenePhase) { if scenePhase == .active { Task { await onboarding.refreshPermissions() } } }
///     }
/// }
/// ```
///
/// ``isFinished`` is read from the store as the model is made, so the app decides at once whether to show onboarding.
///
/// The model writes under "onboarding-ui": every step shown and how the person left it as a notice or info, each
/// permission asked for and its answer, and its progress read and saved. Never a name or anything the person typed;
/// the identifiers of the app's own steps only redacted.
@MainActor
@Observable
public final class OnboardingModel {
    // MARK: What the screen shows

    /// The step showing; nil before ``start()`` and once the person finished.
    public internal(set) var currentStep: OnboardingStep?

    /// Whether the person finished onboarding, now or in an earlier session. Read from the store as the model is made.
    public internal(set) var isFinished: Bool

    /// What the person did at each step so far, as saved.
    public internal(set) var progress: OnboardingProgress

    /// Whether the system's prompt for the current step's permission is showing, from ``requestPermission()``.
    public internal(set) var isRequesting = false

    /// Why the last permission request failed; nil when it didn't. Cleared by the next action.
    public internal(set) var failure: OnboardingError?

    /// The rules of the flow.
    public let policy: OnboardingPolicy

    /// Each permission's status, as last read; a permission is missing until it's read.
    var statuses: [Permission: PermissionStatus] = [:]

    // MARK: Dependencies

    @ObservationIgnored let sources: [Permission: any PermissionSource]
    @ObservationIgnored let store: any KeyValueStore
    @ObservationIgnored let key: String
    @ObservationIgnored let log: Log

    // MARK: The session

    // `history` and `revisited` stay observed: ``canGoBack`` and ``visibleSteps`` read them.

    /// The steps shown before the current one in this session, for ``goBack()``.
    var history: [OnboardingStep] = []
    /// Every step shown in this session, which shows again going forward after the person went back.
    var revisited: Set<OnboardingStep> = []
    /// Whether ``start()`` is reading the statuses.
    @ObservationIgnored var isStarting = false
    /// The last order number given to a status read or write: each read takes one as it starts, and each answer
    /// from a prompt takes one as it arrives.
    @ObservationIgnored var lastStatusOrder = 0
    /// The order number of the status kept for each permission, so a read that began before a newer status was
    /// kept can't replace it.
    @ObservationIgnored var statusOrders: [Permission: Int] = [:]

    /// Creates a model, reading the person's progress from `store`.
    ///
    /// - Parameters:
    ///   - policy: The flow's steps and rules.
    ///   - permissions: A source for every permission the policy's steps ask for: ``NotificationPermissionSource``,
    ///     ``SystemContactsPermissionSource`` and ``LocationPermissionSource`` in the app.
    ///   - store: Where the progress is kept, such as Core's `UserDefaultsKeyValueStore`.
    ///   - key: The key the progress is saved under in `store`.
    ///   - log: Where the model writes what it does, under "onboarding-ui"; nothing by default.
    ///
    /// - Precondition: `permissions` has one source for each permission, and one for every permission the policy's
    ///   steps ask for. Breaking this stops the app, in release builds too.
    public init(
        policy: OnboardingPolicy,
        permissions: [any PermissionSource] = [],
        store: any KeyValueStore,
        key: String = "onboarding.progress",
        log: Log = .disabled
    ) {
        var log = log
        log.category = "onboarding-ui"
        let sources = Dictionary(permissions.map { ($0.permission, $0) }) { first, _ in first }
        precondition(sources.count == permissions.count, "One source for each permission")
        for permission in policy.permissions {
            precondition(sources[permission] != nil, "Every permission step needs a source for its permission")
        }
        self.policy = policy
        self.sources = sources
        self.store = store
        self.key = key
        self.log = log
        let progress = Self.readProgress(from: store, key: key, log: log)
        self.progress = progress
        isFinished = progress.isFinished
    }

    // MARK: Derived state

    /// The current step's permission as a screen shows it; nil when the current step asks for none.
    public var currentPermissionState: PermissionState? {
        currentStep?.permission.flatMap(permissionState(for:))
    }

    /// `permission` as a screen shows it, with its status as last read; nil until ``start()`` or
    /// ``refreshPermissions()`` reads it, and for a permission the model has no source for.
    public func permissionState(for permission: Permission) -> PermissionState? {
        statuses[permission].map { PermissionState(permission: permission, status: $0) }
    }

    /// Whether the person may skip the current step.
    public var canSkip: Bool {
        currentStep.map(policy.isSkippable) ?? false
    }

    /// Whether there's a step this session showed before the current one, to go back to.
    public var canGoBack: Bool {
        currentStep != nil && !history.isEmpty
    }

    /// The steps the flow shows, in order, for a page indicator: those shown this session, and those still to come
    /// whose permission, if they have one, the system can still ask for. Steps done in an earlier session aren't
    /// among them.
    public var visibleSteps: [OnboardingStep] {
        guard currentStep != nil else { return [] }
        return policy.steps.filter { step in
            policy.shows(step, progress: progress, statuses: statuses, revisited: revisited)
        }
    }

    // MARK: Starting

    /// Reads the person's progress again and every permission's status, then shows the step they left at, or the
    /// first. Once a step is showing, it only reads the statuses again, as ``refreshPermissions()`` does.
    ///
    /// The progress is read again because an app launched in the background before the device's first unlock can
    /// read its settings as empty: a model made then would take a person long through onboarding for a new one.
    public func start() async {
        guard !isStarting else {
            log.debug("Already starting")
            return
        }
        if currentStep != nil {
            await refreshPermissions()
            return
        }
        progress = Self.readProgress(from: store, key: key, log: log)
        isFinished = progress.isFinished
        guard !isFinished else {
            log.debug("Onboarding is finished: nothing to show")
            return
        }
        isStarting = true
        for permission in policy.permissions {
            await read(permission)
        }
        isStarting = false
        guard currentStep == nil, !isFinished else { return }
        let move = policy.resume(progress: progress, statuses: statuses)
        notePassedOver(move.passedOver)
        guard let step = move.step else {
            log.notice("No step left to show")
            finishFlow()
            return
        }
        if progress.hasBegun {
            log.notice("Resuming onboarding after \(progress.completedCount + progress.skippedCount) steps")
        } else {
            log.notice("Starting onboarding with \(policy.steps.count) steps")
        }
        show(step)
    }

    // MARK: Moving

    /// Shows `step`, keeping the one showing for ``goBack()``.
    func show(_ step: OnboardingStep) {
        if let currentStep, currentStep != step {
            history.append(currentStep)
        }
        currentStep = step
        revisited.insert(step)
        log.notice("Showing step \(step: step)")
    }

    /// Goes on from `step` to the next step to show, or finishes when there's none.
    func moveOn(from step: OnboardingStep) {
        let move = policy.move(after: step, progress: progress, statuses: statuses, revisited: revisited)
        notePassedOver(move.passedOver)
        if let next = move.step {
            show(next)
        } else {
            finishFlow()
        }
    }

    /// Records that the person finished, and saves it.
    func finishFlow() {
        progress.markFinished()
        save()
        currentStep = nil
        isFinished = true
        history = []
        revisited = []
        log.notice("Finished onboarding: \(progress.completedCount) steps completed, \(progress.skippedCount) skipped")
    }

    /// Records what the person did at `step`, and saves it.
    func record(_ outcome: OnboardingProgress.Outcome, for step: OnboardingStep) {
        progress.record(outcome, for: step)
        save()
    }

    /// Notes each permission step the flow passed over, with its permission's status.
    func notePassedOver(_ steps: [OnboardingStep]) {
        for step in steps {
            let status = step.permission.flatMap { statuses[$0] } ?? .notDetermined
            log.debug("Passing over step \(step: step): its permission is \(status: status)")
        }
    }

    // MARK: Permissions

    /// Reads `permission`'s status from its source, noting a change.
    ///
    /// A read that began before a newer status was kept, such as the answer to a prompt that arrived while the
    /// source was being read, is dropped: what it read is older than what the model knows.
    func read(_ permission: Permission) async {
        guard let source = sources[permission] else { return }
        let order = nextStatusOrder()
        let status = await source.status
        guard order > statusOrders[permission, default: 0] else {
            log.debug("Dropping a read of permission \(permission: permission) that began before a newer status")
            return
        }
        keep(status, for: permission, order: order)
    }

    /// Keeps `status`, just learned, as `permission`'s, noting a change from the status kept before.
    func update(_ permission: Permission, to status: PermissionStatus) {
        keep(status, for: permission, order: nextStatusOrder())
    }

    /// The next order number for a status read or write.
    private func nextStatusOrder() -> Int {
        lastStatusOrder += 1
        return lastStatusOrder
    }

    private func keep(_ status: PermissionStatus, for permission: Permission, order: Int) {
        statusOrders[permission] = order
        let previous = statuses[permission]
        statuses[permission] = status
        if let previous, previous != status {
            log.notice("Permission \(permission: permission) changed from \(status: previous) to \(status: status)")
        } else if previous == nil {
            log.debug("Read permission \(permission: permission) as \(status: status)")
        }
    }

    // MARK: Storage

    /// Saves the progress under the model's key.
    func save() {
        do {
            store.save(try JSONEncoder().encode(progress), to: key)
            log.debug("Saved the progress: \(progress.completedCount) completed, \(progress.skippedCount) skipped")
        } catch {
            log.error("Couldn't save the progress: \(error)")
        }
    }

    /// The progress saved under `key`; none when there's none, or it can't be read.
    static func readProgress(from store: any KeyValueStore, key: String, log: Log) -> OnboardingProgress {
        guard let data = store.load(key) else {
            log.debug("No progress saved: onboarding begins at the start")
            return OnboardingProgress()
        }
        do {
            let progress = try JSONDecoder().decode(OnboardingProgress.self, from: data)
            log.debug("Read the progress: finished \(progress.isFinished), \(progress.completedCount) completed")
            return progress
        } catch {
            log.warning("Couldn't read the saved progress, so onboarding begins at the start: \(error)")
            return OnboardingProgress()
        }
    }
}
