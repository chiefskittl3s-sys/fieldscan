import Foundation
import CoreLocation
import SwiftUI

// MARK: - Categories & roles

enum ThreatCategory: String, CaseIterable, Codable, Identifiable {
    case alpr, acoustic, bodycam, leGear, camera, glasses, drone, tracker, skimmer, pentest, watchlist, none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .alpr: return "Plate-reader camera"
        case .acoustic: return "Acoustic sensor"
        case .bodycam: return "Body / in-car camera"
        case .leGear: return "Fleet / public-safety gear"
        case .camera: return "Security camera"
        case .glasses: return "Camera glasses"
        case .drone: return "Drone"
        case .tracker: return "Item tracker"
        case .skimmer: return "Serial BT module"
        case .pentest: return "Hacking gadget"
        case .watchlist: return "Watchlist"
        case .none: return "Unclassified"
        }
    }

    var symbol: String {
        switch self {
        case .alpr: return "camera.metering.center.weighted"
        case .acoustic: return "waveform"
        case .bodycam: return "video.badge.waveform"
        case .leGear: return "antenna.radiowaves.left.and.right"
        case .camera: return "web.camera"
        case .glasses: return "eyeglasses"
        case .drone: return "airplane"
        case .tracker: return "location.viewfinder"
        case .skimmer: return "creditcard.trianglebadge.exclamationmark"
        case .pentest: return "terminal"
        case .watchlist: return "star.fill"
        case .none: return "dot.radiowaves.left.and.right"
        }
    }

    var color: Color {
        switch self {
        case .alpr: return Color(red: 1.0, green: 0.18, blue: 0.53)
        case .acoustic: return .orange
        case .bodycam: return Color(red: 0.35, green: 0.55, blue: 1.0)
        case .leGear: return .cyan
        case .camera: return .teal
        case .glasses: return .purple
        case .drone: return .yellow
        case .tracker: return .mint
        case .skimmer: return .red
        case .pentest: return .green
        case .watchlist: return Color(red: 1.0, green: 0.85, blue: 0.2)
        case .none: return Color.white.opacity(0.55)
        }
    }
}

/// Roles used to recognise a patrol vehicle: several kinds of police-type gear moving together.
enum Role: String, Codable {
    case bodyCam, plateReader, radio, vehicleRouter, printer, ruggedLaptop, policeCamera, radar, none

    var title: String {
        switch self {
        case .bodyCam: return "body cam"
        case .plateReader: return "mobile plate reader"
        case .radio: return "radio"
        case .vehicleRouter: return "vehicle router"
        case .printer: return "mobile printer"
        case .ruggedLaptop: return "rugged laptop"
        case .policeCamera: return "in-car video"
        case .radar: return "speed radar"
        case .none: return ""
        }
    }
}

enum Confidence: Int, Comparable {
    case weak = 0, low, medium, high
    static func < (a: Confidence, b: Confidence) -> Bool { a.rawValue < b.rawValue }
    init(score: Int) {
        switch score {
        case 75...: self = .high
        case 50...: self = .medium
        case 25...: self = .low
        default: self = .weak
        }
    }
    var title: String { ["Weak", "Low", "Medium", "High"][rawValue] }
}

enum Source: String, Codable {
    case phoneBLE, sensorBLE, wifiAP, wifiClient, remoteID

    var title: String {
        switch self {
        case .phoneBLE: return "Bluetooth (iPhone)"
        case .sensorBLE: return "Bluetooth (sensor)"
        case .wifiAP: return "Wi-Fi network"
        case .wifiClient: return "Wi-Fi device"
        case .remoteID: return "Wi-Fi Remote ID"
        }
    }
    var shortTitle: String {
        switch self {
        case .phoneBLE, .sensorBLE: return "BLE"
        case .wifiAP, .wifiClient: return "Wi-Fi"
        case .remoteID: return "RID"
        }
    }
    var isWiFi: Bool { self == .wifiAP || self == .wifiClient || self == .remoteID }
}

struct Evidence: Hashable, Identifiable {
    var id: String { label }
    let label: String
    let points: Int
    let category: ThreatCategory
    let role: Role
    let group: String   // clues in the same group aren't independent; only the strongest counts
}

struct DroneInfo: Equatable {
    var uasID: String?
    var operatorID: String?
    var latitude: Double?
    var longitude: Double?
    var altitudeM: Double?
    var speedMS: Double?
    var heading: Double?
    var operatorLatitude: Double?
    var operatorLongitude: Double?

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    var operatorCoordinate: CLLocationCoordinate2D? {
        guard let operatorLatitude, let operatorLongitude else { return nil }
        return CLLocationCoordinate2D(latitude: operatorLatitude, longitude: operatorLongitude)
    }
}

// MARK: - Sighting

struct Sighting: Identifiable {
    let id: String
    let source: Source
    var mac: String?
    var bssid: String?
    var ssid: String?
    var channel: Int?
    var encrypted: Bool?
    var frameKinds: Set<String> = []

    var name: String?
    var companyIDs: Set<UInt16> = []
    var manufacturerHex: String?
    var uuid16: Set<UInt16> = []
    var uuid128: Set<String> = []
    var serviceData16: [UInt16: [UInt8]] = [:]
    var payloadTokens: Set<String> = []
    var appleFindMyType: UInt8?
    var hasRemoteID = false
    var txPower: Int?
    var connectable = false
    var vendor: String?

    var rssi: Int
    var smoothedRSSI: Double
    var minRSSI: Int
    var maxRSSI: Int
    var rssiSeries: [Int: Int] = [:]  // unix second -> rssi, last ~120 s
    var firstSeen: Date
    var lastSeen: Date
    var packetCount = 0

    var evidence: [Evidence] = []
    var score = 0
    var category: ThreatCategory = .none
    var role: Role = .none
    var label = ""
    var drone: DroneInfo?

    var firstCoordinate: CLLocationCoordinate2D?
    var lastCoordinate: CLLocationCoordinate2D?
    var bestCoordinate: CLLocationCoordinate2D?
    var bestCoordinateRSSI: Double = -200

    var featuresDirty = true

    init(id: String, source: Source, rssi: Int, now: Date) {
        self.id = id
        self.source = source
        self.rssi = rssi
        self.smoothedRSSI = Double(rssi)
        self.minRSSI = rssi
        self.maxRSSI = rssi
        self.firstSeen = now
        self.lastSeen = now
    }

    var confidence: Confidence { Confidence(score: score) }
    var isFlagged: Bool { category != .none && score >= 25 }
    var isStale: Bool { Date().timeIntervalSince(lastSeen) > (source.isWiFi ? 30 : 20) }

    var isRandomMAC: Bool {
        guard let m = mac ?? bssid, m.count >= 2, let b = UInt8(m.prefix(2), radix: 16) else { return false }
        return b & 0x02 != 0
    }

    var displayName: String {
        if let ssid, !ssid.isEmpty { return ssid }
        if let name, !name.isEmpty { return name }
        if let id = drone?.uasID { return "Drone \(id)" }
        if isFlagged { return label }
        if source == .wifiAP { return "Hidden network" }
        if let vendor { return "\(vendor) device" }
        if let c = companyIDs.first, let v = CompanyIDs.name(for: c) { return "\(v) device" }
        return "Unnamed device"
    }

    var bars: Int {
        switch Int(smoothedRSSI.rounded()) {
        case (-60)...: return 4
        case (-70)...: return 3
        case (-82)...: return 2
        case (-92)...: return 1
        default: return 0
        }
    }

    /// Rough distance from signal strength (log-distance path loss). Treat as a hint only.
    var estimatedMeters: Double {
        let atOneMeter: Double
        if let txPower { atOneMeter = Double(txPower - 41) }
        else { atOneMeter = source.isWiFi ? -40 : -59 }
        let n = source.isWiFi ? 2.7 : 2.4
        return min(max(pow(10, (atOneMeter - smoothedRSSI) / (10 * n)), 0.3), 500)
    }

    var macOrID: String { mac ?? bssid ?? id }

    struct FeatureSnapshot: Equatable {
        var name: String?, ssid: String?, companyIDs: Set<UInt16>, uuid16: Set<UInt16>, uuid128: Set<String>
        var payloadTokens: Set<String>, frameKinds: Set<String>, hasRemoteID: Bool, appleFindMyType: UInt8?
        var serviceDataKeys: Set<UInt16>
    }
    var featureSnapshot: FeatureSnapshot {
        FeatureSnapshot(name: name, ssid: ssid, companyIDs: companyIDs, uuid16: uuid16, uuid128: uuid128,
                        payloadTokens: payloadTokens, frameKinds: frameKinds, hasRemoteID: hasRemoteID,
                        appleFindMyType: appleFindMyType, serviceDataKeys: Set(serviceData16.keys))
    }
}

// MARK: - Bluetooth SIG company identifiers (subset, for display)

enum CompanyIDs {
    static let table: [UInt16: String] = [
        0x0006: "Microsoft", 0x000D: "Texas Instruments", 0x004C: "Apple", 0x0059: "Nordic",
        0x0075: "Samsung", 0x0087: "Garmin", 0x009E: "Bose", 0x00E0: "Google", 0x0157: "Huami",
        0x0171: "Amazon", 0x01AB: "Meta", 0x02E5: "Espressif", 0x034D: "Axon/TASER",
        0x038F: "Xiaomi", 0x03C2: "Snap", 0x0499: "Ruuvi", 0x04EC: "Motorola Solutions",
        0x058E: "Meta", 0x060C: "Vuzix", 0x09C8: "XUNTONG (Flock)", 0x0D53: "Luxottica",
        0x0E29: "Flipper Devices"
    ]
    static func name(for id: UInt16) -> String? { table[id] }
}

extension Data {
    var hexString: String { map { String(format: "%02X", $0) }.joined() }
}

extension Array where Element == UInt8 {
    var hexString: String { map { String(format: "%02X", $0) }.joined() }

    init?(hex: String) {
        let chars = Array(hex.utf8)
        guard chars.count % 2 == 0 else { return nil }
        var out: [UInt8] = []
        out.reserveCapacity(chars.count / 2)
        var i = 0
        while i < chars.count {
            guard let hi = Self.nibble(chars[i]), let lo = Self.nibble(chars[i + 1]) else { return nil }
            out.append(hi << 4 | lo)
            i += 2
        }
        self = out
    }

    private static func nibble(_ c: UInt8) -> UInt8? {
        switch c {
        case 48...57: return c - 48
        case 65...70: return c - 55
        case 97...102: return c - 87
        default: return nil
        }
    }

    func containsASCII(_ token: String) -> Bool {
        let t = Array(token.utf8)
        guard !t.isEmpty, count >= t.count else { return false }
        for i in 0...(count - t.count) where self[i] == t[0] {
            if Array(self[i..<(i + t.count)]) == t { return true }
        }
        return false
    }
}

extension CLLocationCoordinate2D {
    func distance(to other: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude))
    }
}

extension Date {
    var ago: String {
        let s = Int(Date().timeIntervalSince(self))
        if s < 5 { return "now" }
        if s < 60 { return "\(s)s ago" }
        if s < 3600 { return "\(s / 60)m ago" }
        return "\(s / 3600)h ago"
    }
}
