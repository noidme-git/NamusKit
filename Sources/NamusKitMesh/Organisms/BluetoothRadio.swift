@preconcurrency import CoreBluetooth
import Foundation
import NamusKitCore

/// A Bluetooth LE radio for a ``Mesh``: it takes both roles at once, so two devices find each other whichever starts
/// first.
///
/// As a peripheral it advertises the app's service and offers one characteristic that nearby devices write datagrams
/// to and subscribe to for datagrams back. As a central it scans for the same service, connects to the devices it
/// finds, and subscribes to their characteristic. Each connection either way is a link with its own ``Mesh/LinkID``.
/// Two devices in range usually end up with a link in each direction; each closes on its own, and the mesh sends over
/// one of them.
///
/// Pick a service ID and a characteristic ID of your own (any random UUIDs), and use the same ones in every build of
/// the app that should mesh together.
///
/// ```swift
/// let radio = BluetoothRadio(
///     serviceID: UUID(uuidString: "E806EACF-AEDE-4809-A676-C79BA615E690")!,
///     characteristicID: UUID(uuidString: "6BCA5F50-B4DD-413E-9106-D9CC802C2EB0")!
/// )
/// ```
///
/// The app's Info.plist needs `NSBluetoothAlwaysUsageDescription`. Starting the radio the first time asks for
/// permission. See <doc:RunningInTheBackground> for what changes while the app isn't in front.
public actor BluetoothRadio: Mesh.Radio {
    let queue: DispatchSerialQueue
    let serviceUUID: CBUUID
    let characteristicUUID: CBUUID
    let restorationIdentifier: String?
    /// The radio's clock, started when the radio was made: connection attempts' deadlines are its readings.
    let stopwatch: Stopwatch
    let log: Log

    var delegate: Delegate?
    var centralManager: CBCentralManager?
    var peripheralManager: CBPeripheralManager?
    var continuation: AsyncStream<Mesh.RadioEvent>.Continuation?
    var availability = Mesh.Availability.unknown

    /// Devices this radio is connecting to as a central, before their characteristic is ready, within the most
    /// connections it makes as a central and each for at most ``connectionTimeout``.
    var attempts: ConnectionAttempts<UUID, CBPeripheral>
    /// Waits for the next connection attempt's time to run out.
    var attemptDeadline: Task<Void, Never>?
    /// Devices this radio is linked to as a central, with the characteristic it writes to, by their identifier.
    var peripheralLinks: [UUID: (peripheral: CBPeripheral, characteristic: CBCharacteristic)] = [:]
    /// Devices linked to this radio as a peripheral, those subscribed to its characteristic, by their identifier.
    var centralLinks: [UUID: CBCentral] = [:]
    /// Each open link's ID, by role and device identifier.
    var links = RadioLinkTable<UUID>()
    var characteristic: CBMutableCharacteristic?
    var isServiceAdded = false
    /// Sends waiting for room in Bluetooth's buffer, by the link they wait on, each under its own token.
    var waitingSends: [Mesh.LinkID: [UInt64: CheckedContinuation<Void, Never>]] = [:]
    var lastSendToken: UInt64 = 0

    /// How long a connection as a central may take, from asking for it until its link is ready: CoreBluetooth's own
    /// attempts never end, and one to a device that left would hold its connection for ever.
    static let connectionTimeout: Duration = .seconds(10)

    /// The radio's executor is the queue CoreBluetooth calls its delegates on, so delegate calls run on the actor.
    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    /// Creates a radio for one service. It doesn't touch Bluetooth until ``start()``.
    ///
    /// - Parameters:
    ///   - serviceID: The service the radio advertises and scans for: the same in every device of the mesh.
    ///   - characteristicID: The characteristic within it that carries datagrams.
    ///   - restorationIdentifier: Lets the system relaunch the app in the background for Bluetooth events and hand
    ///     back its connections. Pass one only when the app has the `bluetooth-central` and `bluetooth-peripheral`
    ///     background modes, and create and start the radio early in every launch.
    ///   - maximumConnections: The most devices this radio connects to as a central, those it's still connecting to
    ///     included. Devices also connect to it, so it can have more links than this.
    ///   - clock: The clock that times connection attempts: one that hasn't made its link within 10 seconds is given
    ///     up, so a device that left frees its connection.
    ///   - log: Where the radio writes what happens, under the category "mesh.bluetooth", with devices and links
    ///     redacted.
    public init(
        serviceID: UUID,
        characteristicID: UUID,
        restorationIdentifier: String? = nil,
        maximumConnections: Int = 8,
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        queue = DispatchSerialQueue(label: "mesh.bluetooth")
        serviceUUID = CBUUID(nsuuid: serviceID)
        characteristicUUID = CBUUID(nsuuid: characteristicID)
        self.restorationIdentifier = restorationIdentifier
        stopwatch = Stopwatch(clock)
        attempts = ConnectionAttempts(limit: maximumConnections, timeout: Self.connectionTimeout)
        var log = log
        log.category = "mesh.bluetooth"
        self.log = log
    }

    // MARK: Radio

    /// Starts advertising and scanning once Bluetooth is on, and returns what happens from then on.
    public func start() async -> AsyncStream<Mesh.RadioEvent> {
        continuation?.finish()
        let (stream, continuation) = AsyncStream.makeStream(of: Mesh.RadioEvent.self)
        self.continuation = continuation
        log.info("Starting")
        if centralManager == nil {
            let delegate = Delegate(radio: self)
            self.delegate = delegate
            var centralOptions: [String: Any] = [CBCentralManagerOptionShowPowerAlertKey: false]
            var peripheralOptions: [String: Any] = [CBPeripheralManagerOptionShowPowerAlertKey: false]
            if let restorationIdentifier {
                centralOptions[CBCentralManagerOptionRestoreIdentifierKey] = restorationIdentifier
                peripheralOptions[CBPeripheralManagerOptionRestoreIdentifierKey] = restorationIdentifier
            }
            let restoring = restorationIdentifier != nil
            log.debug("Making the Bluetooth managers, \(public: restoring ? "with" : "without") state restoration")
            centralManager = CBCentralManager(delegate: delegate, queue: queue, options: centralOptions)
            peripheralManager = CBPeripheralManager(delegate: delegate, queue: queue, options: peripheralOptions)
        }
        updateAvailability(reportingUnchanged: true)
        return stream
    }

    /// Stops advertising and scanning, and closes every link.
    public func stop() async {
        centralManager?.stopScan()
        for peripheral in endAllAttempts() {
            centralManager?.cancelPeripheralConnection(peripheral)
        }
        for link in peripheralLinks.values {
            centralManager?.cancelPeripheralConnection(link.peripheral)
        }
        peripheralManager?.stopAdvertising()
        peripheralManager?.removeAllServices()
        isServiceAdded = false
        characteristic = nil
        closeAllLinks()
        continuation?.finish()
        continuation = nil
        log.info("Stopped")
    }

    /// Writes a datagram to the device at the other end of `link`, waiting while Bluetooth's buffer is full.
    ///
    /// - Throws: ``MeshError/linkClosed`` when the link isn't open, closes while the write waits, or the waiting task
    ///   is cancelled.
    public func send(_ datagram: Data, over link: Mesh.LinkID) async throws(MeshError) {
        while true {
            guard let endpoint = links.endpoint(of: link) else {
                log.debug("Can't write to \(redacted: link): it's closed")
                throw .linkClosed
            }
            switch endpoint.role {
            case .central:
                guard let target = peripheralLinks[endpoint.device] else { throw .linkClosed }
                if target.peripheral.canSendWriteWithoutResponse {
                    target.peripheral.writeValue(datagram, for: target.characteristic, type: .withoutResponse)
                    return
                }
            case .peripheral:
                guard let central = centralLinks[endpoint.device], let characteristic, let peripheralManager else {
                    throw .linkClosed
                }
                if peripheralManager.updateValue(datagram, for: characteristic, onSubscribedCentrals: [central]) {
                    return
                }
            }
            log.debug("Bluetooth can't take more for \(redacted: link) yet: waiting for room")
            try await waitForRoom(on: link)
        }
    }

    /// Disconnects the device at the other end of `link`. A device linked as a central can't be disconnected from
    /// this side, so the radio forgets its link instead.
    public func disconnect(_ link: Mesh.LinkID) async {
        guard let endpoint = links.endpoint(of: link) else { return }
        log.info("Disconnecting \(redacted: link), as asked")
        switch endpoint.role {
        case .central:
            if let target = peripheralLinks[endpoint.device] {
                centralManager?.cancelPeripheralConnection(target.peripheral)
            }
        case .peripheral:
            closeLink(.peripheral, to: endpoint.device)
        }
    }

    // MARK: State

    func managerStateChanged() {
        updateAvailability()
    }

    /// Works out whether Bluetooth can be used from both managers' states, and reports it when it changed, or always
    /// when `reportingUnchanged`, as a new stream starts with it.
    func updateAvailability(reportingUnchanged: Bool = false) {
        guard let centralManager, let peripheralManager else { return }
        let states = [centralManager.state, peripheralManager.state]
        let newAvailability: Mesh.Availability
        if states.contains(.unauthorized) {
            newAvailability = .unauthorized
        } else if states.contains(.unsupported) {
            newAvailability = .unsupported
        } else if states.contains(.poweredOff) || states.contains(.resetting) {
            newAvailability = .poweredOff
        } else if states.allSatisfy({ $0 == .poweredOn }) {
            newAvailability = .available
        } else {
            newAvailability = .unknown
        }
        if newAvailability != .available {
            // Bluetooth drops every connection when it goes off, without a callback for each.
            if links.count > 0 || attempts.count > 0 {
                log.debug("Bluetooth isn't available: dropping every link")
            }
            _ = endAllAttempts()
            isServiceAdded = false
            characteristic = nil
            closeAllLinks()
        }
        let isChanged = newAvailability != availability
        if isChanged {
            log.debug("Bluetooth is now \(public: String(describing: newAvailability))")
        }
        availability = newAvailability
        if isChanged || reportingUnchanged {
            continuation?.yield(.availabilityChanged(newAvailability))
        }
        if newAvailability == .available, continuation != nil {
            startScanning()
            startAdvertising()
        }
    }

    // MARK: Links

    /// Closes the link to `device` in `role`, leaving its link in the other role open.
    func closeLink(_ role: RadioLinkTable<UUID>.Role, to device: UUID) {
        switch role {
        case .central:
            peripheralLinks[device] = nil
        case .peripheral:
            centralLinks[device] = nil
        }
        guard let link = links.close(role, to: device) else { return }
        log.debug("Closed \(redacted: link)")
        resumeWaitingSends(on: link)
        continuation?.yield(.linkClosed(link))
    }

    func closeAllLinks() {
        peripheralLinks.removeAll()
        centralLinks.removeAll()
        for link in links.removeAll() {
            resumeWaitingSends(on: link)
            continuation?.yield(.linkClosed(link))
        }
    }

    /// Waits until Bluetooth has room for another write on `link`, or the link closes.
    ///
    /// - Throws: ``MeshError/linkClosed`` when the waiting task is cancelled.
    func waitForRoom(on link: Mesh.LinkID) async throws(MeshError) {
        lastSendToken += 1
        let token = lastSendToken
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume()
                    return
                }
                waitingSends[link, default: [:]][token] = continuation
            }
        } onCancel: {
            Task { await self.cancelWait(token, on: link) }
        }
        if Task.isCancelled {
            throw .linkClosed
        }
    }

    /// Ends one cancelled send's wait.
    func cancelWait(_ token: UInt64, on link: Mesh.LinkID) {
        waitingSends[link]?.removeValue(forKey: token)?.resume()
    }

    func resumeWaitingSends(on link: Mesh.LinkID) {
        for continuation in (waitingSends.removeValue(forKey: link) ?? [:]).values {
            continuation.resume()
        }
    }
}
