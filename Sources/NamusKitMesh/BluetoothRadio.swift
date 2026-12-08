@preconcurrency import CoreBluetooth
import Foundation
import NamusKitCore

/// A Bluetooth LE radio for a ``Mesh``: it takes both roles at once, so two devices find each other whichever starts
/// first.
///
/// As a peripheral it advertises the app's service and offers one characteristic that nearby devices write datagrams
/// to and subscribe to for datagrams back. As a central it scans for the same service, connects to the devices it
/// finds, and subscribes to their characteristic. Each connection either way is a link. Two devices in range usually
/// end up with a link in each direction; the mesh sends over one of them.
///
/// Pick a service ID and a characteristic ID of your own (any random UUIDs), and use the same ones in every build of
/// the app that should mesh together.
///
/// ```swift
/// let radio = BluetoothRadio(
///     serviceID: UUID(uuidString: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E")!,
///     characteristicID: UUID(uuidString: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")!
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
    let maximumConnections: Int
    let log: Log

    var delegate: Delegate?
    var centralManager: CBCentralManager?
    var peripheralManager: CBPeripheralManager?
    var continuation: AsyncStream<Mesh.RadioEvent>.Continuation?
    var availability = Mesh.Availability.unknown

    /// Devices this radio is connecting to as a central, before their characteristic is ready.
    var pending: [UUID: CBPeripheral] = [:]
    /// Devices this radio is linked to as a central, with the characteristic it writes to.
    var peripheralLinks: [UUID: (peripheral: CBPeripheral, characteristic: CBCharacteristic)] = [:]
    /// Devices linked to this radio as a peripheral: those subscribed to its characteristic.
    var centralLinks: [UUID: CBCentral] = [:]
    var characteristic: CBMutableCharacteristic?
    var isServiceAdded = false
    /// Sends waiting for room in Bluetooth's buffer, by the link they wait on.
    var waitingSends: [UUID: [CheckedContinuation<Void, Never>]] = [:]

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
    ///   - maximumConnections: The most devices this radio connects to as a central. Devices also connect to it, so
    ///     it can have more links than this.
    ///   - log: Where the radio writes what happens, under the category "bluetooth".
    public init(
        serviceID: UUID,
        characteristicID: UUID,
        restorationIdentifier: String? = nil,
        maximumConnections: Int = 8,
        log: Log = .disabled
    ) {
        queue = DispatchSerialQueue(label: "mesh.bluetooth")
        serviceUUID = CBUUID(nsuuid: serviceID)
        characteristicUUID = CBUUID(nsuuid: characteristicID)
        self.restorationIdentifier = restorationIdentifier
        self.maximumConnections = max(1, maximumConnections)
        var log = log
        log.category = "bluetooth"
        self.log = log
    }

    // MARK: Radio

    /// Starts advertising and scanning once Bluetooth is on, and returns what happens from then on.
    public func start() async -> AsyncStream<Mesh.RadioEvent> {
        continuation?.finish()
        let (stream, continuation) = AsyncStream.makeStream(of: Mesh.RadioEvent.self)
        self.continuation = continuation
        if centralManager == nil {
            let delegate = Delegate(radio: self)
            self.delegate = delegate
            var centralOptions: [String: Any] = [CBCentralManagerOptionShowPowerAlertKey: false]
            var peripheralOptions: [String: Any] = [CBPeripheralManagerOptionShowPowerAlertKey: false]
            if let restorationIdentifier {
                centralOptions[CBCentralManagerOptionRestoreIdentifierKey] = restorationIdentifier
                peripheralOptions[CBPeripheralManagerOptionRestoreIdentifierKey] = restorationIdentifier
            }
            centralManager = CBCentralManager(delegate: delegate, queue: queue, options: centralOptions)
            peripheralManager = CBPeripheralManager(delegate: delegate, queue: queue, options: peripheralOptions)
        }
        updateAvailability(reportingUnchanged: true)
        return stream
    }

    /// Stops advertising and scanning, and closes every link.
    public func stop() async {
        centralManager?.stopScan()
        for peripheral in pending.values {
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
    }

    /// Writes a datagram to the device at the other end of `link`, waiting while Bluetooth's buffer is full.
    ///
    /// - Throws: ``MeshError/linkClosed`` when the link isn't open, or closes while the write waits.
    public func send(_ datagram: Data, over link: Mesh.LinkID) async throws(MeshError) {
        let id = link.rawValue
        while true {
            if let peripheralLink = peripheralLinks[id] {
                if peripheralLink.peripheral.canSendWriteWithoutResponse {
                    peripheralLink.peripheral.writeValue(
                        datagram,
                        for: peripheralLink.characteristic,
                        type: .withoutResponse
                    )
                    return
                }
            } else if let central = centralLinks[id], let characteristic, let peripheralManager {
                if peripheralManager.updateValue(datagram, for: characteristic, onSubscribedCentrals: [central]) {
                    return
                }
            } else {
                throw .linkClosed
            }
            await withCheckedContinuation { continuation in
                waitingSends[id, default: []].append(continuation)
            }
        }
    }

    /// Disconnects the device at the other end of `link`. A device linked as a central can't be disconnected from
    /// this side, so the radio forgets its link instead.
    public func disconnect(_ link: Mesh.LinkID) async {
        let id = link.rawValue
        if let peripheralLink = peripheralLinks[id] {
            centralManager?.cancelPeripheralConnection(peripheralLink.peripheral)
        } else if centralLinks[id] != nil {
            closeLink(id)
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
            pending.removeAll()
            isServiceAdded = false
            characteristic = nil
            closeAllLinks()
        }
        let isChanged = newAvailability != availability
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

    func closeLink(_ id: UUID) {
        peripheralLinks[id] = nil
        centralLinks[id] = nil
        resumeWaitingSends(on: id)
        continuation?.yield(.linkClosed(Mesh.LinkID(id)))
    }

    func closeAllLinks() {
        for id in Array(peripheralLinks.keys) + Array(centralLinks.keys) {
            closeLink(id)
        }
    }

    func resumeWaitingSends(on id: UUID) {
        for continuation in waitingSends.removeValue(forKey: id) ?? [] {
            continuation.resume()
        }
    }
}
