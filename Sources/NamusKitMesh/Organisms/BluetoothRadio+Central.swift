@preconcurrency import CoreBluetooth
import Foundation

// The central role: scanning for the service, connecting, and subscribing to each device's characteristic.
extension BluetoothRadio {
    func startScanning() {
        guard let centralManager, centralManager.state == .poweredOn else { return }
        log.debug("Scanning for the mesh service")
        centralManager.scanForPeripherals(
            withServices: [serviceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    func discovered(_ peripheral: CBPeripheral) {
        let id = peripheral.identifier
        guard continuation != nil, !attempts.contains(id), peripheralLinks[id] == nil else { return }
        guard beginAttempt(to: peripheral) else {
            log.debug("Left \(redacted: id) unconnected: \(attempts.limit) connections are the most")
            return
        }
        log.debug("Connecting to \(redacted: id)")
        centralManager?.connect(peripheral)
    }

    /// Begins an attempt to connect to `peripheral` when there's room for it, and returns whether there was.
    private func beginAttempt(to peripheral: CBPeripheral) -> Bool {
        let linked = links.count(in: .central)
        guard attempts.begin(peripheral.identifier, target: peripheral, linked: linked, at: stopwatch.elapsed) else {
            return false
        }
        peripheral.delegate = delegate
        waitForAttemptDeadline()
        return true
    }

    /// Waits for the next connection attempt's time to run out, unless that wait is under way: later attempts run out
    /// later, and each wait sets the next.
    private func waitForAttemptDeadline() {
        guard attemptDeadline == nil, let deadline = attempts.nextDeadline else { return }
        attemptDeadline = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self?.attemptDeadlinePassed()
        }
    }

    /// Gives up the attempts whose time ran out, so their connections are free, and looks for their devices again.
    private func attemptDeadlinePassed() {
        attemptDeadline = nil
        let expired = attempts.removeExpired(at: stopwatch.elapsed)
        for peripheral in expired {
            log.warning("Gave up connecting to \(redacted: peripheral.identifier): no link within \(attempts.timeout)")
            centralManager?.cancelPeripheralConnection(peripheral)
        }
        if !expired.isEmpty {
            scanAgain()
        }
        waitForAttemptDeadline()
    }

    /// Ends every connection attempt, and stops waiting for their time to run out; returns their devices.
    func endAllAttempts() -> [CBPeripheral] {
        attemptDeadline?.cancel()
        attemptDeadline = nil
        return attempts.removeAll()
    }

    /// Scans again, so devices reported once are found when they come back: scanning without duplicates reports a
    /// device once.
    private func scanAgain() {
        centralManager?.stopScan()
        if continuation != nil {
            startScanning()
        }
    }

    func connected(_ peripheral: CBPeripheral) {
        guard attempts.contains(peripheral.identifier) else {
            log.debug("Cancelled a connection to \(redacted: peripheral.identifier) no longer wanted")
            centralManager?.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.discoverServices([serviceUUID])
    }

    func discoveredServices(of peripheral: CBPeripheral) {
        guard let service = peripheral.services?.first(where: { $0.uuid == serviceUUID }) else {
            log.warning("\(redacted: peripheral.identifier) doesn't offer the mesh service: disconnecting")
            centralManager?.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.discoverCharacteristics([characteristicUUID], for: service)
    }

    func discoveredCharacteristics(of peripheral: CBPeripheral, for service: CBService) {
        guard let characteristic = service.characteristics?.first(where: { $0.uuid == characteristicUUID }) else {
            log.warning("\(redacted: peripheral.identifier) doesn't offer the mesh characteristic: disconnecting")
            centralManager?.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.setNotifyValue(true, for: characteristic)
    }

    func notificationStateChanged(of peripheral: CBPeripheral, for characteristic: CBCharacteristic) {
        let id = peripheral.identifier
        guard characteristic.isNotifying, attempts.end(id) != nil else {
            if !characteristic.isNotifying {
                log.debug("\(redacted: id) stopped notifying: disconnecting")
                centralManager?.cancelPeripheralConnection(peripheral)
            }
            return
        }
        guard let link = links.open(.central, to: id) else { return }
        peripheralLinks[id] = (peripheral, characteristic)
        // ATT values are at most 512 bytes, whatever the connection's MTU.
        let length = min(512, peripheral.maximumWriteValueLength(for: .withoutResponse))
        continuation?.yield(.linkOpened(link, maximumDatagramLength: length))
        log.debug("Linked to \(redacted: id) as a central: \(redacted: link)")
    }

    func received(_ value: Data, from peripheral: CBPeripheral) {
        guard let link = links.link(.central, to: peripheral.identifier) else { return }
        continuation?.yield(.received(value, over: link))
    }

    func disconnected(_ peripheral: CBPeripheral) {
        let id = peripheral.identifier
        log.debug("\(redacted: id) disconnected")
        attempts.end(id)
        closeLink(.central, to: id)
        scanAgain()
    }

    func servicesInvalidated(on peripheral: CBPeripheral) {
        log.debug("\(redacted: peripheral.identifier) changed its services: disconnecting")
        centralManager?.cancelPeripheralConnection(peripheral)
    }

    func failedToConnect(_ peripheral: CBPeripheral, error: (any Error)?) {
        log.warning("Couldn't connect to \(redacted: peripheral.identifier): \(error)")
        disconnected(peripheral)
    }

    func readyToWrite(to peripheral: CBPeripheral) {
        if let link = links.link(.central, to: peripheral.identifier) {
            resumeWaitingSends(on: link)
        }
    }

    func restorePeripherals(_ ids: [UUID]) {
        guard let centralManager else { return }
        log.notice("Restoring \(ids.count) connection(s) the system kept while the app wasn't running")
        for peripheral in centralManager.retrievePeripherals(withIdentifiers: ids) {
            guard beginAttempt(to: peripheral) else {
                log.debug("""
                    Let a restored connection to \(redacted: peripheral.identifier) go: \(attempts.limit) connections \
                    are the most
                    """)
                centralManager.cancelPeripheralConnection(peripheral)
                continue
            }
            if peripheral.state == .connected {
                peripheral.discoverServices([serviceUUID])
            }
        }
    }
}
