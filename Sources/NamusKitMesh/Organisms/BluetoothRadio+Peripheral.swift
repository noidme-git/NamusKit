@preconcurrency import CoreBluetooth
import Foundation

// The peripheral role: offering the service, advertising it, and taking writes and subscriptions.
extension BluetoothRadio {
    func startAdvertising() {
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
            log.debug("Adding the mesh service")
            peripheralManager.add(service)
        }
        guard !peripheralManager.isAdvertising else { return }
        log.debug("Advertising the mesh service")
        peripheralManager.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [serviceUUID]])
    }

    func serviceAdded(error: (any Error)?) {
        guard error != nil else {
            log.debug("Added the mesh service")
            return
        }
        log.error("Couldn't add the mesh service: \(error)")
        isServiceAdded = false
        characteristic = nil
    }

    func subscribed(_ central: CBCentral) {
        let id = central.identifier
        guard continuation != nil, let link = links.open(.peripheral, to: id) else { return }
        centralLinks[id] = central
        let length = min(512, central.maximumUpdateValueLength)
        continuation?.yield(.linkOpened(link, maximumDatagramLength: length))
        log.debug("Linked to \(redacted: id) as a peripheral: \(redacted: link)")
    }

    func unsubscribed(_ central: CBCentral) {
        log.debug("\(redacted: central.identifier) unsubscribed")
        closeLink(.peripheral, to: central.identifier)
    }

    func received(_ writes: [Write]) {
        for write in writes where write.characteristicID == characteristicUUID.uuidString {
            guard let link = links.link(.peripheral, to: write.centralID) else { continue }
            continuation?.yield(.received(write.value, over: link))
        }
    }

    func readyToUpdateSubscribers() {
        for id in centralLinks.keys {
            if let link = links.link(.peripheral, to: id) {
                resumeWaitingSends(on: link)
            }
        }
    }

    /// Replaces the service the system restored with a fresh one, so the radio holds the characteristic it sends on.
    /// Devices subscribed to the old one subscribe again.
    func restoreService() {
        log.notice("Adding the mesh service afresh after the system restored the radio")
        peripheralManager?.removeAllServices()
        isServiceAdded = false
        characteristic = nil
    }

    /// A write a central made to the radio's characteristic.
    struct Write: Sendable {
        var centralID: UUID
        var characteristicID: String
        var value: Data
    }
}
