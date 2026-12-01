import Foundation

/// Decoder for ASTM F3411 / FAA Remote ID messages (25-byte messages).
enum RemoteID {
    /// BLE legacy service data on UUID 0xFFFA: [app code 0x0D][counter][message(25)]
    static func decodeBLEServiceData(_ d: [UInt8], into info: inout DroneInfo) -> Bool {
        guard d.count >= 27, d[0] == 0x0D else { return false }
        return decode(message: Array(d[2..<27]), into: &info)
    }

    @discardableResult
    static func decode(message m: [UInt8], into info: inout DroneInfo) -> Bool {
        guard m.count >= 25 else { return false }
        let type = m[0] >> 4
        switch type {
        case 0x0: // Basic ID
            if let id = ascii(m[2..<22]) { info.uasID = id }
            return true
        case 0x1: // Location / vector
            let flags = m[1]
            var dir = Double(m[2])
            if flags & 0x02 != 0 { dir += 180 }
            if m[2] <= 179 { info.heading = dir }
            let rawSpeed = Double(m[3])
            info.speedMS = flags & 0x01 != 0 ? rawSpeed * 0.75 + 255 * 0.25 : rawSpeed * 0.25
            let lat = Double(int32(m, 5)) * 1e-7
            let lon = Double(int32(m, 9)) * 1e-7
            if abs(lat) <= 90, abs(lon) <= 180, !(lat == 0 && lon == 0) {
                info.latitude = lat
                info.longitude = lon
            }
            let geo = Double(uint16(m, 15))
            if geo != 0 { info.altitudeM = geo * 0.5 - 1000 }
            return true
        case 0x4: // System (operator location)
            let lat = Double(int32(m, 2)) * 1e-7
            let lon = Double(int32(m, 6)) * 1e-7
            if abs(lat) <= 90, abs(lon) <= 180, !(lat == 0 && lon == 0) {
                info.operatorLatitude = lat
                info.operatorLongitude = lon
            }
            return true
        case 0x5: // Operator ID
            if let id = ascii(m[2..<22]) { info.operatorID = id }
            return true
        case 0xF: // Message pack (BLE5 extended adverts)
            guard m.count >= 3, m[1] == 25 else { return false }
            let n = Int(m[2])
            var ok = false
            for k in 0..<n {
                let start = 3 + k * 25
                guard start + 25 <= m.count else { break }
                ok = decode(message: Array(m[start..<(start + 25)]), into: &info) || ok
            }
            return ok
        case 0x2, 0x3: // Authentication, Self-ID: valid but not displayed
            return true
        default:
            return false
        }
    }

    private static func int32(_ b: [UInt8], _ o: Int) -> Int32 {
        Int32(bitPattern: UInt32(b[o]) | UInt32(b[o + 1]) << 8 | UInt32(b[o + 2]) << 16 | UInt32(b[o + 3]) << 24)
    }
    private static func uint16(_ b: [UInt8], _ o: Int) -> UInt16 {
        UInt16(b[o]) | UInt16(b[o + 1]) << 8
    }
    private static func ascii(_ s: ArraySlice<UInt8>) -> String? {
        let t = String(decoding: s.filter { $0 >= 0x20 && $0 < 0x7F }, as: UTF8.self)
            .trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nil : t
    }
}
