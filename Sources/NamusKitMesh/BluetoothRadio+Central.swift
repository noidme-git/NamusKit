@preconcurrency import CoreBluetooth
import Foundation

// The central role: scanning for the service, connecting, and subscribing to each device's characteristic.
extension BluetoothRadio {
    func startScanning() {
        guard let centralManager, centralManager.state == .poweredOn else { return }
        centralManager.scanForPeripherals(
            withServices: [serviceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    func discovered(_ peripheral: CBPeripheral) {
        let id = peripheral.identifier
        guard continuation != nil, pending[id] == nil, peripheralLinks[id] == nil,
              pending.count + peripheralLinks.count < maximumConnections
        else { return }
        pending[id] = peripheral
        peripheral.delegate = delegate
        centralManager?.connect(peripheral)
    }

    func connected(_ peripheral: CBPeripheral) {
        guard pending[peripheral.identifier] != nil else {
            centralManager?.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.discoverServices([serviceUUID])
    }

    func discoveredServices(of peripheral: CBPeripheral) {
        guard let service = peripheral.services?.first(where: { $0.uuid == serviceUUID }) else {
            centralManager?.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.discoverCharacteristics([characteristicUUID], for: service)
    }

    func discoveredCharacteristics(of peripheral: CBPeripheral, for service: CBService) {
        guard let characteristic = service.characteristics?.first(where: { $0.uuid == characteristicUUID }) else {
            centralManager?.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.setNotifyValue(true, for: characteristic)
    }

    func notificationStateChanged(of peripheral: CBPeripheral, for characteristic: CBCharacteristic) {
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

    func received(_ value: Data, from peripheral: CBPeripheral) {
        let id = peripheral.identifier
        guard peripheralLinks[id] != nil else { return }
        continuation?.yield(.received(value, over: Mesh.LinkID(id)))
    }

    func disconnected(_ peripheral: CBPeripheral) {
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

    func servicesInvalidated(on peripheral: CBPeripheral) {
        centralManager?.cancelPeripheralConnection(peripheral)
    }

    func readyToWrite(to peripheral: CBPeripheral) {
        resumeWaitingSends(on: peripheral.identifier)
    }

    func restorePeripherals(_ ids: [UUID]) {
        guard let centralManager else { return }
        for peripheral in centralManager.retrievePeripherals(withIdentifiers: ids) {
            peripheral.delegate = delegate
            pending[peripheral.identifier] = peripheral
            if peripheral.state == .connected {
                peripheral.discoverServices([serviceUUID])
            }
        }
    }
}
