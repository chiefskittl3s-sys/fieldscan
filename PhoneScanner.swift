import Foundation
import CoreBluetooth
import Observation
import UIKit

/// The iPhone's own Bluetooth LE radio. Sees advert content but not MAC addresses.
@Observable
final class PhoneScanner: NSObject, CBCentralManagerDelegate {
    var state: CBManagerState = .unknown
    var isScanning = false

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private let engine: DetectionEngine

    init(engine: DetectionEngine) {
        self.engine = engine
        super.init()
    }

    func start() {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main,
                                       options: [CBCentralManagerOptionShowPowerAlertKey: true])
        }
        engine.location.start()
        isScanning = true
        UIApplication.shared.isIdleTimerDisabled = true
        begin()
    }

    func stop() {
        isScanning = false
        central?.stopScan()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func begin() {
        guard isScanning, let central, central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        state = central.state
        begin()
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let rssi = RSSI.intValue
        guard rssi < 0, rssi != 127 else { return }
        let f = AdvertFeatures.from(coreBluetooth: advertisementData, peripheralName: peripheral.name)
        let connectable = (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue ?? false

        engine.ingest(id: "ios:" + peripheral.identifier.uuidString, source: .phoneBLE, rssi: rssi) { s in
            s.apply(f)
            s.connectable = connectable
        }
    }
}

extension Sighting {
    /// Merge one advertisement's content into this sighting.
    mutating func apply(_ f: AdvertFeatures) {
        if let n = f.name, !n.isEmpty { name = n }
        if let m = f.manufacturer, m.count >= 2 {
            companyIDs.insert(UInt16(m[0]) | UInt16(m[1]) << 8)
            manufacturerHex = m.hexString
            if m[0] == 0x4C, m[1] == 0x00, m.count >= 4, m[2] == 0x12, m[3] == 0x19 { appleFindMyType = 0x12 }
        }
        uuid16.formUnion(f.uuid16)
        uuid128.formUnion(f.uuid128)
        for (k, v) in f.serviceData16 { serviceData16[k] = v }
        if let t = f.txPower { txPower = t }
        for token in Classifier.payloadTokens where f.rawForTokens.containsASCII(token) {
            payloadTokens.insert(token)
        }
        if let rid = f.serviceData16[0xFFFA] {
            var d = drone ?? DroneInfo()
            if RemoteID.decodeBLEServiceData(rid, into: &d) { drone = d; hasRemoteID = true }
        }
    }
}
