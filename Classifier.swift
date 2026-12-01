import Foundation
import CoreBluetooth

// MARK: - Rule model (tables live in the generated SignatureData.swift)

struct SignatureRule {
    enum Match {
        case oui(String)                         // 6 or 7 hex chars, no separators
        case company(UInt16)
        case uuid16(UInt16)
        case uuid16Range(ClosedRange<UInt16>)
        case uuid16Frame(UInt16, firstByte: UInt8)
        case uuid128(String)
        case name(String, caseSensitive: Bool)
        case ssid(String)
        case payloadToken(String)
        case appleFindMy(type: UInt8)
    }
    let match: Match
    let category: ThreatCategory
    let role: Role
    let points: Int
    let label: String
}

/// Parsed BLE advertisement content, from either CoreBluetooth or raw AD bytes from the sensor.
struct AdvertFeatures {
    var name: String?
    var manufacturer: [UInt8]?
    var uuid16: [UInt16] = []
    var uuid128: [String] = []
    var serviceData16: [UInt16: [UInt8]] = [:]
    var txPower: Int?
    var rawForTokens: [UInt8] = []

    /// Parse raw advertising data (AD structures).
    static func parse(raw: [UInt8]) -> AdvertFeatures {
        var f = AdvertFeatures()
        f.rawForTokens = raw
        var i = 0
        while i + 1 < raw.count {
            let len = Int(raw[i])
            if len == 0 || i + 1 + len > raw.count { break }
            let type = raw[i + 1]
            let v = Array(raw[(i + 2)..<(i + 1 + len)])
            switch type {
            case 0x08, 0x09:
                f.name = String(decoding: v, as: UTF8.self)
            case 0xFF:
                f.manufacturer = v
            case 0x02, 0x03:
                var k = 0
                while k + 1 < v.count { f.uuid16.append(UInt16(v[k]) | UInt16(v[k + 1]) << 8); k += 2 }
            case 0x06, 0x07:
                var k = 0
                while k + 15 < v.count {
                    let bytes = Array(v[k..<(k + 16)].reversed())
                    f.uuid128.append(UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                                                 bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15])).uuidString)
                    k += 16
                }
            case 0x16:
                if v.count >= 2 {
                    let u = UInt16(v[0]) | UInt16(v[1]) << 8
                    f.serviceData16[u] = Array(v.dropFirst(2))
                    f.uuid16.append(u)
                }
            case 0x0A:
                if let b = v.first { f.txPower = Int(Int8(bitPattern: b)) }
            default:
                break
            }
            i += 1 + len
        }
        return f
    }

    /// Build from CoreBluetooth's advertisement dictionary.
    static func from(coreBluetooth ad: [String: Any], peripheralName: String?) -> AdvertFeatures {
        var f = AdvertFeatures()
        f.name = (ad[CBAdvertisementDataLocalNameKey] as? String) ?? peripheralName
        if let m = ad[CBAdvertisementDataManufacturerDataKey] as? Data { f.manufacturer = [UInt8](m) }
        var uuids = (ad[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        uuids += (ad[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID]) ?? []
        uuids += (ad[CBAdvertisementDataSolicitedServiceUUIDsKey] as? [CBUUID]) ?? []
        let sd = (ad[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data]) ?? [:]
        uuids += sd.keys
        for u in uuids {
            let b = [UInt8](u.data)
            if b.count == 2 { f.uuid16.append(UInt16(b[0]) << 8 | UInt16(b[1])) }
            else if b.count == 16 { f.uuid128.append(u.uuidString.uppercased()) }
        }
        for (u, d) in sd {
            let b = [UInt8](u.data)
            if b.count == 2 { f.serviceData16[UInt16(b[0]) << 8 | UInt16(b[1])] = [UInt8](d) }
        }
        f.txPower = (ad[CBAdvertisementDataTxPowerLevelKey] as? NSNumber)?.intValue
        var raw = f.manufacturer ?? []
        for d in sd.values { raw += [UInt8](d) }
        f.rawForTokens = raw
        return f
    }
}

// MARK: - Classifier

enum Classifier {
    private struct Compiled {
        let rule: SignatureRule
        let regex: NSRegularExpression?
        let group: String
    }

    private static let compiled: [Compiled] = SignatureData.rules.map { (r: SignatureRule) -> Compiled in
        switch r.match {
        case .name(let p, let cs):
            return Compiled(rule: r, regex: try? NSRegularExpression(pattern: p, options: cs ? [] : [.caseInsensitive]), group: "name")
        case .ssid(let p):
            return Compiled(rule: r, regex: try? NSRegularExpression(pattern: p, options: [.caseInsensitive]), group: "ssid")
        case .oui: return Compiled(rule: r, regex: nil, group: "oui")
        case .company: return Compiled(rule: r, regex: nil, group: "company")
        case .uuid16, .uuid16Range, .uuid16Frame, .uuid128: return Compiled(rule: r, regex: nil, group: "uuid")
        case .payloadToken: return Compiled(rule: r, regex: nil, group: "payload")
        case .appleFindMy: return Compiled(rule: r, regex: nil, group: "findmy")
        }
    }

    static let payloadTokens: [String] = SignatureData.rules.compactMap {
        if case .payloadToken(let t) = $0.match { return t }
        return nil
    }

    private static func matches(_ re: NSRegularExpression?, _ s: String?) -> Bool {
        guard let re, let s, !s.isEmpty else { return false }
        return re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// Hex prefix (no separators, uppercase) of the MAC relevant for this sighting.
    private static func hexMAC(_ s: Sighting) -> String? {
        guard let m = s.source == .wifiAP ? (s.bssid ?? s.mac) : (s.mac ?? s.bssid) else { return nil }
        return m.replacingOccurrences(of: ":", with: "").uppercased()
    }

    static func evaluate(_ s: inout Sighting, watchlist: [String]) {
        var ev: [Evidence] = []
        let mac = hexMAC(s)

        for c in compiled {
            let r = c.rule
            var hit = false
            switch r.match {
            case .oui(let p): hit = mac?.hasPrefix(p) ?? false
            case .company(let id): hit = s.companyIDs.contains(id)
            case .uuid16(let u): hit = s.uuid16.contains(u)
            case .uuid16Range(let range): hit = s.uuid16.contains { range.contains($0) }
                || s.uuid128.contains { u in
                    // Raven also appears as 0000XXXX-0000-1000-8000-00805F9B34FB style 128-bit UUIDs
                    guard u.hasSuffix("-0000-1000-8000-00805F9B34FB"), let v = UInt16(u.prefix(8).suffix(4), radix: 16) else { return false }
                    return range.contains(v)
                }
            case .uuid16Frame(let u, let first): hit = s.serviceData16[u]?.first == first
            case .uuid128(let u): hit = s.uuid128.contains(u.uppercased())
            case .name: hit = matches(c.regex, s.name)
            case .ssid: hit = matches(c.regex, s.ssid)
            case .payloadToken(let t): hit = s.payloadTokens.contains(t)
            case .appleFindMy(let t): hit = s.appleFindMyType == t
            }
            if hit {
                ev.append(Evidence(label: r.label, points: r.points, category: r.category, role: r.role, group: c.group))
            }
        }

        // Behaviour: Flock cameras send wildcard probe requests from their known prefixes.
        if s.frameKinds.contains("Q"), ev.contains(where: { $0.category == .alpr && $0.group == "oui" }) {
            ev.append(Evidence(label: "Wildcard probe request from a Flock-associated prefix (camera behaviour)",
                               points: 40, category: .alpr, role: .none, group: "behaviour"))
        }
        // Drone Remote ID decoded over Wi-Fi or BLE
        if s.hasRemoteID {
            ev.append(Evidence(label: "Decoded ASTM F3411 Remote ID message", points: 95, category: .drone, role: .none, group: "uuid"))
        }
        // Tracker that has moved with you
        if ev.contains(where: { $0.category == .tracker }),
           let a = s.firstCoordinate, let b = s.lastCoordinate {
            let mins = s.lastSeen.timeIntervalSince(s.firstSeen) / 60
            let meters = a.distance(to: b)
            if mins >= 10 && meters >= 300 {
                ev.append(Evidence(label: String(format: "Has moved with you: %.0f min over %.1f km", mins, meters / 1000),
                                   points: 45, category: .tracker, role: .none, group: "behaviour"))
            }
        }
        // User watchlist
        let hay = [s.name, s.ssid, s.vendor, s.mac, s.bssid, s.manufacturerHex, s.id]
            .compactMap { $0 }.joined(separator: " ").lowercased()
        if let kw = watchlist.first(where: { !$0.isEmpty && hay.contains($0.lowercased()) }) {
            ev.append(Evidence(label: "Matches your watchlist keyword “\(kw)”", points: 60, category: .watchlist, role: .none, group: "watchlist"))
        }

        var seenLabels = Set<String>()
        ev = ev.filter { seenLabels.insert($0.label).inserted }

        // Combine: strongest clue per (category, group), then noisy-OR across independent groups.
        var perCategory: [ThreatCategory: Double] = [:]
        var bestGroup: [String: Evidence] = [:]
        for e in ev {
            let key = e.category.rawValue + "/" + e.group
            if let b = bestGroup[key], b.points >= e.points { continue }
            bestGroup[key] = e
        }
        for e in bestGroup.values {
            let p = Double(e.points) / 100
            perCategory[e.category] = 1 - (1 - (perCategory[e.category] ?? 0)) * (1 - p)
        }
        // Single-packet sightings are less certain
        let persistence = s.packetCount >= 2 ? 1.0 : 0.85

        s.evidence = ev.sorted { $0.points > $1.points }
        if let best = perCategory.max(by: { $0.value < $1.value }) {
            let cat = best.key
            let p = best.value
            s.category = cat
            s.score = min(99, Int((p * persistence * 100).rounded()))
            let top = ev.filter { $0.category == cat }.max { $0.points < $1.points }
            s.label = top?.label ?? cat.title
            s.role = ev.filter { $0.category == cat && $0.role != .none }.max { $0.points < $1.points }?.role ?? .none
        } else {
            s.category = .none
            s.score = 0
            s.label = ""
            s.role = .none
        }
    }
}
