import SwiftUI

struct SignalsScreen: View {
    @Environment(DetectionEngine.self) private var engine
    @Environment(PhoneScanner.self) private var phone
    @AppStorage("hideApple") private var hideApple = false
    @State private var filter = Filter.flagged
    @State private var search = ""

    enum Filter: String, CaseIterable { case flagged = "Flagged", live = "Live", all = "All" }

    private var rows: [Sighting] {
        engine.sightings
            .filter { s in
                switch filter {
                case .flagged: return s.isFlagged
                case .live: return !s.isStale
                case .all: return true
                }
            }
            .filter { s in
                if s.isFlagged { return true }
                if hideApple && s.companyIDs.contains(0x004C) { return false }
                return true
            }
            .filter { s in
                guard !search.isEmpty else { return true }
                let q = search.lowercased()
                return [s.displayName, s.vendor ?? "", s.label, s.mac ?? "", s.bssid ?? ""]
                    .contains { $0.lowercased().contains(q) }
            }
            .sorted { a, b in
                if a.isFlagged != b.isFlagged { return a.isFlagged }
                if a.isStale != b.isStale { return !a.isStale }
                if a.isFlagged && a.score != b.score { return a.score > b.score }
                return a.smoothedRSSI > b.smoothedRSSI
            }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Filter", selection: $filter) {
                        ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                }
                if rows.isEmpty {
                    ContentUnavailableView(phone.isScanning ? "Nothing here yet" : "Not scanning",
                                           systemImage: "dot.radiowaves.left.and.right",
                                           description: Text(phone.isScanning ? "Devices appear as they broadcast." : "Start a scan from the Radar tab."))
                        .listRowBackground(Color.clear)
                }
                ForEach(rows) { s in
                    NavigationLink(value: s.id) { DeviceRow(sighting: s) }
                        .listRowBackground(Theme.card)
                        .swipeActions {
                            Button(engine.muted.contains(s.id) ? "Unmute" : "Mute") { engine.toggleMute(s.id) }
                                .tint(.gray)
                        }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .searchable(text: $search, prompt: "Name, category, vendor")
            .navigationTitle("Signals")
            .navigationDestination(for: String.self) { DeviceDetail(id: $0) }
            .toolbar {
                Button { phone.isScanning ? phone.stop() : phone.start() } label: {
                    Image(systemName: phone.isScanning ? "stop.circle.fill" : "play.circle.fill")
                }
            }
        }
    }
}

struct DeviceRow: View {
    @Environment(DetectionEngine.self) private var engine
    let sighting: Sighting

    var body: some View {
        let s = sighting
        HStack(spacing: 12) {
            Image(systemName: s.isFlagged ? s.category.symbol : (s.source.isWiFi ? "wifi" : "dot.radiowaves.left.and.right"))
                .font(.title3)
                .foregroundStyle(s.isFlagged ? s.category.color : .secondary)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(s.displayName).font(.body.weight(.semibold)).lineLimit(1)
                    if engine.muted.contains(s.id) {
                        Image(systemName: "speaker.slash.fill").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 6) {
                    if s.isFlagged { ConfidencePill(score: s.score) }
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                SignalBars(bars: s.isStale ? 0 : s.bars, color: s.isFlagged ? s.category.color : Theme.accent)
                Text(s.isStale ? s.lastSeen.ago : "\(Int(s.smoothedRSSI)) dBm")
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .opacity(s.isStale ? 0.5 : 1)
    }

    private var subtitle: String {
        var parts: [String] = [sighting.source.shortTitle]
        if sighting.isFlagged { parts.append(sighting.category.title) }
        if let v = sighting.vendor { parts.append(v) }
        if let ch = sighting.channel { parts.append("ch \(ch)") }
        return parts.joined(separator: " · ")
    }
}

struct DeviceDetail: View {
    @Environment(DetectionEngine.self) private var engine
    let id: String

    var body: some View {
        if let s = engine.sightings.first(where: { $0.id == id }) {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: s.isFlagged ? s.category.symbol : (s.source.isWiFi ? "wifi" : "dot.radiowaves.left.and.right"))
                            .font(.largeTitle)
                            .foregroundStyle(s.isFlagged ? s.category.color : .secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(s.displayName).font(.title3.bold())
                            Text(s.isFlagged ? s.category.title : s.source.title).foregroundStyle(.secondary)
                            if s.isFlagged { ConfidencePill(score: s.score) }
                        }
                    }
                }

                if !s.evidence.isEmpty {
                    Section {
                        ForEach(s.evidence) { e in
                            HStack(alignment: .top) {
                                Image(systemName: e.category.symbol).foregroundStyle(e.category.color).frame(width: 22)
                                Text(e.label).font(.subheadline)
                                Spacer()
                                Text("+\(e.points)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Text("Evidence")
                    } footer: {
                        Text("Independent clues are combined; repeats of the same kind of clue only count once. A match is context, not proof of who owns a device or how it's used.")
                    }
                }

                if let d = s.drone {
                    Section("Remote ID") {
                        if let v = d.uasID { row("Serial / UAS ID", v) }
                        if let v = d.operatorID { row("Operator ID", v) }
                        if let lat = d.latitude, let lon = d.longitude { row("Drone position", String(format: "%.5f, %.5f", lat, lon)) }
                        if let a = d.altitudeM { row("Altitude", String(format: "%.0f m", a)) }
                        if let v = d.speedMS { row("Speed", String(format: "%.1f m/s", v)) }
                        if let h = d.heading { row("Heading", String(format: "%.0f°", h)) }
                        if let lat = d.operatorLatitude, let lon = d.operatorLongitude { row("Pilot position", String(format: "%.5f, %.5f", lat, lon)) }
                    }
                }

                Section("Signal") {
                    row("Heard by", s.source.title)
                    row("RSSI now", "\(s.rssi) dBm")
                    row("Range seen", "\(s.minRSSI) to \(s.maxRSSI) dBm")
                    row("Rough distance", String(format: "~%.0f m", s.estimatedMeters))
                    row("Packets", "\(s.packetCount)")
                    row("First seen", s.firstSeen.formatted(date: .omitted, time: .standard))
                    row("Last seen", s.lastSeen.ago)
                }

                Section("Identity") {
                    if let v = s.ssid { row("Network name", v) }
                    if let v = s.name { row("BLE name", v) }
                    if let v = s.mac { row(s.source == .wifiAP ? "Transmitter" : "MAC", v + (s.isRandomMAC ? " (randomized)" : "")) }
                    if let v = s.bssid, s.source == .wifiAP { row("BSSID", v) }
                    row("Vendor", s.vendor ?? (s.isRandomMAC ? "Hidden (random MAC)" : "—"))
                    if let ch = s.channel { row("Channel", "\(ch)") }
                    if let e = s.encrypted { row("Encrypted", e ? "Yes" : "Open") }
                    if !s.frameKinds.isEmpty { row("Frames", s.frameKinds.sorted().map(frameName).joined(separator: ", ")) }
                    if !s.companyIDs.isEmpty {
                        row("Company ID", s.companyIDs.sorted().map { String(format: "0x%04X", $0) + (CompanyIDs.name(for: $0).map { " \($0)" } ?? "") }.joined(separator: ", "))
                    }
                    if !s.uuid16.isEmpty { row("Services", s.uuid16.sorted().map { String(format: "0x%04X", $0) }.joined(separator: ", ")) }
                    ForEach(s.uuid128.sorted(), id: \.self) { u in
                        Text(u).font(.caption.monospaced()).textSelection(.enabled)
                    }
                    if let hex = s.manufacturerHex {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Manufacturer data").foregroundStyle(.secondary)
                            Text(hex).font(.caption.monospaced()).textSelection(.enabled)
                        }
                    }
                }

                Section {
                    Button(engine.muted.contains(s.id) ? "Unmute this device" : "Mute this device") { engine.toggleMute(s.id) }
                    if let key = s.ssid ?? s.name ?? s.mac, !key.isEmpty {
                        Button("Add “\(key)” to watchlist") { engine.addKeyword(key) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Device")
            .navigationBarTitleDisplayMode(.inline)
        } else {
            ContentUnavailableView("Device cleared", systemImage: "questionmark.circle")
        }
    }

    private func frameName(_ k: String) -> String {
        switch k {
        case "B": return "beacon"
        case "S": return "probe response"
        case "P": return "probe request"
        case "Q": return "wildcard probe"
        case "D": return "data"
        default: return k
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }
}
