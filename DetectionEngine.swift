import Foundation
import Observation
import UIKit
import AudioToolbox

struct VehicleGroup: Identifiable, Equatable {
    let id: String
    let memberIDs: [String]
    let roles: [Role]
    let correlated: Bool
    let score: Int
    let firstSeen: Date
    var confidence: Confidence { Confidence(score: score) }
    var summary: String { roles.map { $0.title }.joined(separator: " + ") }
}

/// Central store: every Bluetooth observation lands here,
/// gets fused into a Sighting, classified, correlated and (maybe) alerted on.
@Observable
final class DetectionEngine {
    var sightings: [Sighting] = []
    var vehicles: [VehicleGroup] = []
    var watchlist: [String] = []
    var muted: Set<String> = []
    var latestAlert: AlertEvent?
    var sessionStart = Date()

    struct AlertEvent: Equatable {
        let id = UUID()
        let title: String
        let detail: String
        let category: ThreatCategory
    }

    @ObservationIgnored private var store: [String: Sighting] = [:]
    @ObservationIgnored private var lastAlert: [String: Date] = [:]
    @ObservationIgnored private var alertedVehicles: Set<String> = []
    @ObservationIgnored private var dirty = false
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored let location: LocationTracker

    init(location: LocationTracker) {
        self.location = location
        defaults.register(defaults: ["alertsEnabled": true, "soundEnabled": true, "hideApple": false,
                                     "alertMinScore": 50])
        watchlist = defaults.stringArray(forKey: "watchlist") ?? []
        muted = Set(defaults.stringArray(forKey: "mutedIDs") ?? [])
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
    }

    // MARK: Ingest

    /// Create-or-update a sighting and run classification when its features changed.
    func ingest(id: String, source: Source, rssi: Int, update: (inout Sighting) -> Void) {
        guard rssi < 0, rssi > -110 else { return }
        let now = Date()
        var s = store[id] ?? Sighting(id: id, source: source, rssi: rssi, now: now)
        let before = s.featureSnapshot
        update(&s)
        if before != s.featureSnapshot { s.featuresDirty = true }


        s.rssi = rssi
        s.smoothedRSSI = s.packetCount == 0 ? Double(rssi) : s.smoothedRSSI * 0.7 + Double(rssi) * 0.3
        s.minRSSI = min(s.minRSSI, rssi)
        s.maxRSSI = max(s.maxRSSI, rssi)
        s.lastSeen = now
        s.packetCount += 1
        if s.packetCount == 2 { s.featuresDirty = true }  // persistence affects score
        let sec = Int(now.timeIntervalSince1970)
        s.rssiSeries[sec] = max(s.rssiSeries[sec] ?? -200, rssi)
        if s.rssiSeries.count > 150 { s.rssiSeries = s.rssiSeries.filter { sec - $0.key <= 120 } }

        if let c = location.last?.coordinate {
            if s.firstCoordinate == nil { s.firstCoordinate = c }
            s.lastCoordinate = c
            // Pin where the signal was strongest: the best estimate of where the device is
            if s.smoothedRSSI >= s.bestCoordinateRSSI {
                s.bestCoordinateRSSI = s.smoothedRSSI
                s.bestCoordinate = c
            }
        }

        let wasFlaggedScore = s.score
        if s.featuresDirty {
            Classifier.evaluate(&s, watchlist: watchlist)
            s.featuresDirty = false
        }
        store[id] = s
        dirty = true
        considerAlert(s, previousScore: wasFlaggedScore)
    }

    // MARK: Periodic work

    private func tick() {
        let now = Date()
        // Re-evaluate behaviour clues (trackers following you) and prune old unflagged noise
        var removed = false
        for (id, var s) in store {
            if !s.isFlagged && now.timeIntervalSince(s.lastSeen) > 600 {
                store[id] = nil; removed = true; continue
            }
            if s.category == .tracker && Int(now.timeIntervalSince1970) % 15 == 0 {
                Classifier.evaluate(&s, watchlist: watchlist)
                store[id] = s
            }
        }
        if dirty || removed {
            dirty = false
            sightings = Array(store.values)
            correlateVehicles(now: now)
        }
    }

    /// Group police-type gear that appears together or whose signal rises and falls together.
    private func correlateVehicles(now: Date) {
        let cands = store.values.filter {
            $0.isFlagged && $0.role != .none && now.timeIntervalSince($0.lastSeen) < 45 && !muted.contains($0.id)
        }
        guard cands.count >= 2 else { if !vehicles.isEmpty { vehicles = [] }; return }

        var parent = Array(0..<cands.count)
        func find(_ x: Int) -> Int { var x = x; while parent[x] != x { x = parent[x] }; return x }
        var correlatedPair = Set<Int>()

        for i in 0..<cands.count {
            for j in (i + 1)..<cands.count where cands[i].role != cands[j].role {
                let r = pearson(cands[i].rssiSeries, cands[j].rssiSeries)
                let together = abs(cands[i].firstSeen.timeIntervalSince(cands[j].firstSeen)) <= 30
                if (r ?? 0) >= 0.6 || together {
                    let a = find(i), b = find(j)
                    parent[a] = b
                    if (r ?? 0) >= 0.6 { correlatedPair.insert(i); correlatedPair.insert(j) }
                }
            }
        }
        var groups: [Int: [Int]] = [:]
        for i in 0..<cands.count { groups[find(i), default: []].append(i) }

        var result: [VehicleGroup] = []
        for members in groups.values {
            let roles = Array(Set(members.map { cands[$0].role })).sorted { $0.rawValue < $1.rawValue }
            guard roles.count >= 2 else { continue }
            let corr = members.contains { correlatedPair.contains($0) }
            let score = min(88, 24 + 12 * roles.count + (corr ? 10 : 0))
            let ids = members.map { cands[$0].id }.sorted()
            result.append(VehicleGroup(id: ids.joined(separator: ","), memberIDs: ids, roles: roles,
                                       correlated: corr, score: score,
                                       firstSeen: members.map { cands[$0].firstSeen }.min() ?? now))
        }
        result.sort { $0.score > $1.score }
        if result != vehicles { vehicles = result }

        for v in result where !alertedVehicles.contains(v.id) && v.score >= defaults.integer(forKey: "alertMinScore") {
            alertedVehicles.insert(v.id)
            fire(AlertEvent(title: "Possible patrol vehicle",
                            detail: "\(v.summary) · \(v.confidence.title) confidence",
                            category: .bodycam))
        }
    }

    /// Pearson correlation over seconds both devices were heard (needs ≥ 8 aligned seconds).
    private func pearson(_ a: [Int: Int], _ b: [Int: Int]) -> Double? {
        let keys = Set(a.keys).intersection(b.keys)
        guard keys.count >= 8 else { return nil }
        let xs = keys.map { Double(a[$0]!) }, ys = keys.map { Double(b[$0]!) }
        let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
        var num = 0.0, dx = 0.0, dy = 0.0
        for k in 0..<xs.count {
            num += (xs[k] - mx) * (ys[k] - my)
            dx += (xs[k] - mx) * (xs[k] - mx)
            dy += (ys[k] - my) * (ys[k] - my)
        }
        guard dx > 4, dy > 4 else { return nil }   // flat signals: no information
        return num / (dx.squareRoot() * dy.squareRoot())
    }

    // MARK: Alerts

    private func considerAlert(_ s: Sighting, previousScore: Int) {
        guard s.isFlagged, !muted.contains(s.id) else { return }
        let threshold = defaults.integer(forKey: "alertMinScore")
        guard s.score >= threshold || s.category == .watchlist else { return }
        guard s.packetCount >= 2 || s.score >= 75 else { return }   // confirm weak hits first
        let now = Date()
        let crossed = previousScore < threshold
        let returned = lastAlert[s.id].map { now.timeIntervalSince($0) > 120 } ?? true
        lastAlert[s.id] = now
        guard crossed || returned else { return }
        fire(AlertEvent(title: s.label.isEmpty ? s.category.title : s.label,
                        detail: "\(s.category.title) · \(s.confidence.title) · \(s.source.shortTitle) \(Int(s.smoothedRSSI)) dBm",
                        category: s.category))
    }

    private func fire(_ e: AlertEvent) {
        guard defaults.bool(forKey: "alertsEnabled") else { return }
        latestAlert = e
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        if defaults.bool(forKey: "soundEnabled") { AudioServicesPlaySystemSound(1057) }
    }

    // MARK: User actions

    func addKeyword(_ kw: String) {
        let k = kw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty, !watchlist.contains(where: { $0.caseInsensitiveCompare(k) == .orderedSame }) else { return }
        watchlist.append(k)
        defaults.set(watchlist, forKey: "watchlist")
        reclassifyAll()
    }

    func removeKeywords(at offsets: IndexSet) {
        watchlist.remove(atOffsets: offsets)
        defaults.set(watchlist, forKey: "watchlist")
        reclassifyAll()
    }

    func toggleMute(_ id: String) {
        if muted.contains(id) { muted.remove(id) } else { muted.insert(id) }
        defaults.set(Array(muted), forKey: "mutedIDs")
    }

    func clear() {
        store.removeAll(); lastAlert.removeAll(); alertedVehicles.removeAll()
        sightings = []; vehicles = []
        sessionStart = Date()
    }

    private func reclassifyAll() {
        for (id, var s) in store {
            Classifier.evaluate(&s, watchlist: watchlist)
            store[id] = s
        }
        dirty = true
    }

    func sighting(_ id: String) -> Sighting? { store[id] }
}
