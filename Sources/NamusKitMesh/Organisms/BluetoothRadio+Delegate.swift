@preconcurrency import CoreBluetooth
import Foundation

extension BluetoothRadio {
    /// Takes CoreBluetooth's delegate calls, which come on the radio's queue, and runs them on the radio.
    final class Delegate: NSObject, CBCentralManagerDelegate, CBPeripheralManagerDelegate,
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

        func centralManager(
            _ central: CBCentralManager,
            didFailToConnect peripheral: CBPeripheral,
            error: (any Error)?
        ) {
            onRadio { $0.failedToConnect(peripheral, error: error) }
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
