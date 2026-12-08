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
    private let queue: DispatchSerialQueue
    private let serviceUUID: CBUUID
    private let characteristicUUID: CBUUID
    private let restorationIdentifier: String?
    private let maximumConnections: Int
    private let log: Log

    private var delegate: Delegate?
    private var centralManager: CBCentralManager?
    private var peripheralManager: CBPeripheralManager?
    private var continuation: AsyncStream<Mesh.RadioEvent>.Continuation?
    private var availability = Mesh.Availability.unknown

    /// Devices this radio is connecting to as a central, before their characteristic is ready.
    private var pending: [UUID: CBPeripheral] = [:]
    /// Devices this radio is linked to as a central, with the characteristic it writes to.
    private var peripheralLinks: [UUID: (peripheral: CBPeripheral, characteristic: CBCharacteristic)] = [:]
    /// Devices linked to this radio as a peripheral: those subscribed to its characteristic.
    private var centralLinks: [UUID: CBCentral] = [:]
    private var characteristic: CBMutableCharacteristic?
    private var isServiceAdded = false
    /// Sends waiting for room in Bluetooth's buffer, by the link they wait on.
    private var waitingSends: [UUID: [CheckedContinuation<Void, Never>]] = [:]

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

    fileprivate func managerStateChanged() {
        updateAvailability()
    }

    /// Works out whether Bluetooth can be used from both managers' states, and reports it when it changed, or always
    /// when `reportingUnchanged`, as a new stream starts with it.
    private func updateAvailability(reportingUnchanged: Bool = false) {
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

    // MARK: Central role

    private func startScanning() {
        guard let centralManager, centralManager.state == .poweredOn else { return }
        centralManager.scanForPeripherals(
            withServices: [serviceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    fileprivate func discovered(_ peripheral: CBPeripheral) {
        let id = peripheral.identifier
        guard continuation != nil, pending[id] == nil, peripheralLinks[id] == nil,
              pending.count + peripheralLinks.count < maximumConnections
        else { return }
        pending[id] = peripheral
        peripheral.delegate = delegate
        centralManager?.connect(peripheral)
    }

    fileprivate func connected(_ peripheral: CBPeripheral) {
        guard pending[peripheral.identifier] != nil else {
            centralManager?.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.discoverServices([serviceUUID])
    }

    fileprivate func discoveredServices(of peripheral: CBPeripheral) {
        guard let service = peripheral.services?.first(where: { $0.uuid == serviceUUID }) else {
            centralManager?.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.discoverCharacteristics([characteristicUUID], for: service)
    }

    fileprivate func discoveredCharacteristics(of peripheral: CBPeripheral, for service: CBService) {
        guard let characteristic = service.characteristics?.first(where: { $0.uuid == characteristicUUID }) else {
            centralManager?.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.setNotifyValue(true, for: characteristic)
    }

    fileprivate func notificationStateChanged(of peripheral: CBPeripheral, for characteristic: CBCharacteristic) {
        let id = peripheral.identifier
        guard characteristic.isNotifying, pending.removeValue(forKey: id) != nil else {
            if !characteristic.isNotifying {
                centralManager?.cancelPeripheralConnection(peripheral)
            }
            return
        }
        peripheralLinks[id] = (peripheral, characteristic)
        // ATT values are at most 512 bytes, whatever the connection's MTU.
        let length = min(512, peripheral.maximumWriteValueLength(for: .withoutResponse))
        continuation?.yield(.linkOpened(Mesh.LinkID(id), maximumDatagramLength: length))
        log.debug("Linked to a device as a central")
    }

    fileprivate func received(_ value: Data, from peripheral: CBPeripheral) {
        let id = peripheral.identifier
        guard peripheralLinks[id] != nil else { return }
        continuation?.yield(.received(value, over: Mesh.LinkID(id)))
    }

    fileprivate func disconnected(_ peripheral: CBPeripheral) {
        let id = peripheral.identifier
        pending[id] = nil
        if peripheralLinks[id] != nil {
            closeLink(id)
        }
        // Scanning without duplicates reports a device once; scanning again finds it when it comes back.
        centralManager?.stopScan()
        if continuation != nil {
            startScanning()
        }
    }

    fileprivate func servicesInvalidated(on peripheral: CBPeripheral) {
        centralManager?.cancelPeripheralConnection(peripheral)
    }

    fileprivate func readyToWrite(to peripheral: CBPeripheral) {
        resumeWaitingSends(on: peripheral.identifier)
    }

    fileprivate func restorePeripherals(_ ids: [UUID]) {
        guard let centralManager else { return }
        for peripheral in centralManager.retrievePeripherals(withIdentifiers: ids) {
            peripheral.delegate = delegate
            pending[peripheral.identifier] = peripheral
            if peripheral.state == .connected {
                peripheral.discoverServices([serviceUUID])
            }
        }
    }

    // MARK: Peripheral role

    private func startAdvertising() {
        guard let peripheralManager, peripheralManager.state == .poweredOn else { return }
        if !isServiceAdded {
            let characteristic = CBMutableCharacteristic(
                type: characteristicUUID,
                properties: [.write, .writeWithoutResponse, .notify],
                value: nil,
                permissions: [.writeable]
            )
            let service = CBMutableService(type: serviceUUID, primary: true)
            service.characteristics = [characteristic]
            self.characteristic = characteristic
            isServiceAdded = true
            peripheralManager.add(service)
        }
        guard !peripheralManager.isAdvertising else { return }
        peripheralManager.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [serviceUUID]])
    }

    fileprivate func serviceAdded(error: (any Error)?) {
        guard error != nil else { return }
        log.error("Couldn't add the mesh service: \(error)")
        isServiceAdded = false
        characteristic = nil
    }

    fileprivate func subscribed(_ central: CBCentral) {
        let id = central.identifier
        guard continuation != nil, centralLinks[id] == nil else { return }
        centralLinks[id] = central
        let length = min(512, central.maximumUpdateValueLength)
        continuation?.yield(.linkOpened(Mesh.LinkID(id), maximumDatagramLength: length))
        log.debug("Linked to a device as a peripheral")
    }

    fileprivate func unsubscribed(_ central: CBCentral) {
        let id = central.identifier
        guard centralLinks[id] != nil else { return }
        closeLink(id)
    }

    fileprivate func received(_ writes: [Write]) {
        for write in writes where write.characteristicID == characteristicUUID.uuidString {
            guard centralLinks[write.centralID] != nil else { continue }
            continuation?.yield(.received(write.value, over: Mesh.LinkID(write.centralID)))
        }
    }

    fileprivate func readyToUpdateSubscribers() {
        for id in Array(centralLinks.keys) {
            resumeWaitingSends(on: id)
        }
    }

    /// Replaces the service the system restored with a fresh one, so the radio holds the characteristic it sends on.
    /// Devices subscribed to the old one subscribe again.
    fileprivate func restoreService() {
        peripheralManager?.removeAllServices()
        isServiceAdded = false
        characteristic = nil
    }

    /// A write a central made to the radio's characteristic.
    fileprivate struct Write: Sendable {
        var centralID: UUID
        var characteristicID: String
        var value: Data
    }

    // MARK: Links

    private func closeLink(_ id: UUID) {
        peripheralLinks[id] = nil
        centralLinks[id] = nil
        resumeWaitingSends(on: id)
        continuation?.yield(.linkClosed(Mesh.LinkID(id)))
    }

    private func closeAllLinks() {
        for id in Array(peripheralLinks.keys) + Array(centralLinks.keys) {
            closeLink(id)
        }
    }

    private func resumeWaitingSends(on id: UUID) {
        for continuation in waitingSends.removeValue(forKey: id) ?? [] {
            continuation.resume()
        }
    }
}

extension BluetoothRadio {
    /// Takes CoreBluetooth's delegate calls, which come on the radio's queue, and runs them on the radio.
    private final class Delegate: NSObject, CBCentralManagerDelegate, CBPeripheralManagerDelegate,
        CBPeripheralDelegate, Sendable {
        private weak let radio: BluetoothRadio?

        init(radio: BluetoothRadio) {
            self.radio = radio
        }

        private func onRadio(_ body: (isolated BluetoothRadio) -> Void) {
            radio?.assumeIsolated(body)
        }

        func centralManagerDidUpdateState(_ central: CBCentralManager) {
            onRadio { $0.managerStateChanged() }
        }

        func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
            let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
            let ids = peripherals.map(\.identifier)
            onRadio { $0.restorePeripherals(ids) }
        }

        func centralManager(
            _ central: CBCentralManager,
            didDiscover peripheral: CBPeripheral,
            advertisementData: [String: Any],
            rssi RSSI: NSNumber
        ) {
            onRadio { $0.discovered(peripheral) }
        }

        func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
            onRadio { $0.connected(peripheral) }
        }

        func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
            onRadio { $0.disconnected(peripheral) }
        }

        func centralManager(
            _ central: CBCentralManager,
            didDisconnectPeripheral peripheral: CBPeripheral,
            error: (any Error)?
        ) {
            onRadio { $0.disconnected(peripheral) }
        }

        func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
            onRadio { $0.discoveredServices(of: peripheral) }
        }

        func peripheral(
            _ peripheral: CBPeripheral,
            didDiscoverCharacteristicsFor service: CBService,
            error: (any Error)?
        ) {
            onRadio { $0.discoveredCharacteristics(of: peripheral, for: service) }
        }

        func peripheral(
            _ peripheral: CBPeripheral,
            didUpdateNotificationStateFor characteristic: CBCharacteristic,
            error: (any Error)?
        ) {
            onRadio { $0.notificationStateChanged(of: peripheral, for: characteristic) }
        }

        func peripheral(
            _ peripheral: CBPeripheral,
            didUpdateValueFor characteristic: CBCharacteristic,
            error: (any Error)?
        ) {
            guard let value = characteristic.value else { return }
            onRadio { $0.received(value, from: peripheral) }
        }

        func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
            onRadio { $0.servicesInvalidated(on: peripheral) }
        }

        func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
            onRadio { $0.readyToWrite(to: peripheral) }
        }

        func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
            onRadio { $0.managerStateChanged() }
        }

        func peripheralManager(_ peripheral: CBPeripheralManager, willRestoreState dict: [String: Any]) {
            onRadio { $0.restoreService() }
        }

        func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: (any Error)?) {
            onRadio { $0.serviceAdded(error: error) }
        }

        func peripheralManager(
            _ peripheral: CBPeripheralManager,
            central: CBCentral,
            didSubscribeTo characteristic: CBCharacteristic
        ) {
            onRadio { $0.subscribed(central) }
        }

        func peripheralManager(
            _ peripheral: CBPeripheralManager,
            central: CBCentral,
            didUnsubscribeFrom characteristic: CBCharacteristic
        ) {
            onRadio { $0.unsubscribed(central) }
        }

        func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
            let writes = requests.compactMap { request in
                request.value.map {
                    Write(
                        centralID: request.central.identifier,
                        characteristicID: request.characteristic.uuid.uuidString,
                        value: $0
                    )
                }
            }
            onRadio { $0.received(writes) }
            if let first = requests.first {
                peripheral.respond(to: first, withResult: .success)
            }
        }

        func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
            onRadio { $0.readyToUpdateSubscribers() }
        }
    }
}
