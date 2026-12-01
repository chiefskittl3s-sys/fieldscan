import Foundation

enum Exporter {
    private static let iso = ISO8601DateFormatter()

    static func write(_ sightings: [Sighting]) throws -> [URL] {
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        let base = "fieldscan-\(stamp.string(from: Date()))"
        let dir = FileManager.default.temporaryDirectory
        let csvURL = dir.appendingPathComponent("\(base).csv")
        let jsonURL = dir.appendingPathComponent("\(base).json")
        let sorted = sightings.sorted { $0.firstSeen < $1.firstSeen }
        let rows = sorted.map(dict)

        let cols = ["id", "source", "name", "ssid", "mac", "bssid", "vendor", "channel", "category", "label", "score",
                    "confidence", "evidence", "rssi_last", "rssi_min", "rssi_max", "packets", "first_seen", "last_seen",
                    "best_lat", "best_lon", "drone_id", "drone_lat", "drone_lon", "drone_alt_m", "pilot_lat", "pilot_lon"]
        var csv = cols.joined(separator: ",") + "\n"
        for r in rows {
            csv += cols.map { col -> String in
                guard let v = r[col] else { return "" }
                return escape("\(v)")
            }.joined(separator: ",") + "\n"
        }
        try csv.write(to: csvURL, atomically: true, encoding: .utf8)
        try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys]).write(to: jsonURL)
        return [csvURL, jsonURL]
    }

    private static func dict(_ s: Sighting) -> [String: Any] {
        var d: [String: Any] = [
            "id": s.id, "source": s.source.rawValue,
            "category": s.isFlagged ? s.category.title : "",
            "label": s.isFlagged ? s.label : "",
            "score": s.score, "confidence": s.isFlagged ? s.confidence.title : "",
            "evidence": s.evidence.map { "\($0.label) (+\($0.points))" }.joined(separator: "; "),
            "rssi_last": s.rssi, "rssi_min": s.minRSSI, "rssi_max": s.maxRSSI, "packets": s.packetCount,
            "first_seen": iso.string(from: s.firstSeen), "last_seen": iso.string(from: s.lastSeen)
        ]
        if let v = s.name { d["name"] = v }
        if let v = s.ssid { d["ssid"] = v }
        if let v = s.mac { d["mac"] = v }
        if let v = s.bssid { d["bssid"] = v }
        if let v = s.vendor { d["vendor"] = v }
        if let v = s.channel { d["channel"] = v }
        if let c = s.bestCoordinate { d["best_lat"] = c.latitude; d["best_lon"] = c.longitude }
        if let dr = s.drone {
            if let v = dr.uasID { d["drone_id"] = v }
            if let v = dr.latitude { d["drone_lat"] = v }
            if let v = dr.longitude { d["drone_lon"] = v }
            if let v = dr.altitudeM { d["drone_alt_m"] = v }
            if let v = dr.operatorLatitude { d["pilot_lat"] = v }
            if let v = dr.operatorLongitude { d["pilot_lon"] = v }
        }
        return d
    }

    private static func escape(_ v: String) -> String {
        guard v.contains(",") || v.contains("\"") || v.contains("\n") else { return v }
        return "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
