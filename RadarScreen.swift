import SwiftUI

struct RadarScreen: View {
    @Environment(DetectionEngine.self) private var engine
    @Environment(PhoneScanner.self) private var phone
    @AppStorage("hideApple") private var hideApple = false

    private var live: [Sighting] {
        engine.sightings.filter { s in
            !s.isStale
            && !(hideApple && s.companyIDs.contains(0x004C) && !s.isFlagged)
        }
    }
    private var flagged: [Sighting] {
        engine.sightings
            .filter { $0.isFlagged && !engine.muted.contains($0.id) }
            .sorted { ($0.isStale ? 0 : 1, $0.score) > ($1.isStale ? 0 : 1, $1.score) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    BluetoothStatus()

                    RadarView(sightings: live, scanning: phone.isScanning)
                        .padding(.horizontal, 8)

                    Text("Ring = signal strength. Direction isn't measured — dot angle is only for spacing.")
                        .font(.caption2).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    HStack(spacing: 10) {
                        StatTile(value: "\(live.count)", label: "Live now")
                        StatTile(value: "\(engine.sightings.count)", label: "Seen total")
                        StatTile(value: "\(flagged.filter { !$0.isStale }.count)", label: "Flagged", highlight: !flagged.isEmpty)
                    }

                    Button {
                        phone.isScanning ? phone.stop() : phone.start()
                    } label: {
                        Label(phone.isScanning ? "Stop scan" : "Start scan",
                              systemImage: phone.isScanning ? "stop.fill" : "play.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(phone.isScanning ? .gray : Theme.accent)

                    if !engine.vehicles.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("POSSIBLE PATROL VEHICLE").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                            ForEach(engine.vehicles) { v in VehicleCard(group: v) }
                        }
                    }

                    if !flagged.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("FLAGGED").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                            ForEach(flagged.prefix(12)) { s in
                                NavigationLink(value: s.id) { DeviceRow(sighting: s) }
                                    .buttonStyle(.plain)
                                    .padding(.horizontal, 10)
                                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("FieldScan")
            .navigationDestination(for: String.self) { DeviceDetail(id: $0) }
        }
    }
}

struct VehicleCard: View {
    @Environment(DetectionEngine.self) private var engine
    let group: VehicleGroup
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "car.side.fill").foregroundStyle(ThreatCategory.bodycam.color)
                Text(group.summary).font(.subheadline.weight(.semibold))
                Spacer()
                ConfidencePill(score: group.score)
            }
            Text(group.correlated ? "Signals rise and fall together — likely moving as one vehicle."
                                  : "Appeared within 30 s of each other.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(group.memberIDs, id: \.self) { id in
                if let s = engine.sighting(id) {
                    NavigationLink(value: id) {
                        Text("• \(s.label)  \(Int(s.smoothedRSSI)) dBm").font(.caption)
                    }
                }
            }
        }
        .padding(12)
        .background(ThreatCategory.bodycam.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct StatTile: View {
    let value: String
    let label: String
    var highlight = false
    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.title2.monospacedDigit().weight(.bold))
                .foregroundStyle(highlight ? Theme.accent : .primary)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct RadarView: View {
    let sightings: [Sighting]
    let scanning: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !scanning)) { timeline in
            Canvas { ctx, size in
                let r = min(size.width, size.height) / 2 - 4
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let accent = Theme.accent

                for i in 1...4 {
                    let rr = r * CGFloat(i) / 4
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                               with: .color(accent.opacity(0.22)), lineWidth: 1)
                }
                var cross = Path()
                cross.move(to: CGPoint(x: c.x - r, y: c.y)); cross.addLine(to: CGPoint(x: c.x + r, y: c.y))
                cross.move(to: CGPoint(x: c.x, y: c.y - r)); cross.addLine(to: CGPoint(x: c.x, y: c.y + r))
                ctx.stroke(cross, with: .color(accent.opacity(0.12)), lineWidth: 1)

                if scanning {
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    let a = (t.truncatingRemainder(dividingBy: 3.0) / 3.0) * 2 * .pi
                    for k in 0..<12 {
                        let start = a - Double(k + 1) * 0.06
                        var wedge = Path()
                        wedge.move(to: c)
                        wedge.addArc(center: c, radius: r, startAngle: .radians(start), endAngle: .radians(start + 0.06), clockwise: false)
                        wedge.closeSubpath()
                        ctx.fill(wedge, with: .color(accent.opacity(0.28 * (1 - Double(k) / 12))))
                    }
                    var line = Path()
                    line.move(to: c)
                    line.addLine(to: CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)))
                    ctx.stroke(line, with: .color(accent), lineWidth: 1.5)
                }

                for s in sightings {
                    let strength = min(max((-s.smoothedRSSI - 35) / 65, 0), 1)
                    let dist = r * (0.08 + 0.88 * strength)
                    var h: UInt64 = 1469598103934665603
                    for b in s.id.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
                    let ang = Double(h % 3600) / 3600 * 2 * .pi
                    let p = CGPoint(x: c.x + dist * cos(ang), y: c.y + dist * sin(ang))
                    let size: CGFloat = s.isFlagged ? 11 : (s.source.isWiFi ? 5 : 6)
                    let color = s.isFlagged ? s.category.color : (s.source.isWiFi ? Color.cyan.opacity(0.6) : Color.white.opacity(0.6))
                    if s.isFlagged {
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - size, y: p.y - size, width: size * 2, height: size * 2)),
                                 with: .color(color.opacity(0.25)))
                    }
                    let rect = CGRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size)
                    if s.source.isWiFi {
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color))
                    } else {
                        ctx.fill(Path(ellipseIn: rect), with: .color(color))
                    }
                }
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(.white))
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
