import SwiftUI
import CoreBluetooth

struct ContentView: View {
    @Environment(DetectionEngine.self) private var engine
    @State private var banner: DetectionEngine.AlertEvent?

    var body: some View {
        TabView {
            RadarScreen()
                .tabItem { Label("Radar", systemImage: "dot.radiowaves.left.and.right") }
            SignalsScreen()
                .tabItem { Label("Signals", systemImage: "list.bullet.rectangle") }
            MapScreen()
                .tabItem { Label("Map", systemImage: "map") }
            SetupScreen()
                .tabItem { Label("Setup", systemImage: "slider.horizontal.3") }
        }
        .overlay(alignment: .top) {
            if let b = banner {
                AlertBanner(event: b)
                    .padding(.horizontal)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: engine.latestAlert) { _, new in
            guard let new else { return }
            withAnimation(.spring) { banner = new }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                if banner?.id == new.id { withAnimation { banner = nil } }
            }
        }
    }
}

struct AlertBanner: View {
    let event: DetectionEngine.AlertEvent
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: event.category.symbol)
                .font(.title2)
                .foregroundStyle(event.category.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(.headline).lineLimit(2)
                Text(event.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(event.category.color.opacity(0.7), lineWidth: 1))
    }
}

struct SignalBars: View {
    let bars: Int
    var color: Color = Theme.accent
    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < bars ? (i == 3 ? color : Color.white) : Color.white.opacity(0.15))
                    .frame(width: 4, height: CGFloat(5 + i * 4))
            }
        }
    }
}

struct ConfidencePill: View {
    let score: Int
    var body: some View {
        let c = Confidence(score: score)
        Text("\(c.title) \(score)")
            .font(.caption2.weight(.bold).monospacedDigit())
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color(c).opacity(0.2), in: Capsule())
            .foregroundStyle(color(c))
    }
    private func color(_ c: Confidence) -> Color {
        switch c {
        case .high: return Theme.accent
        case .medium: return .orange
        case .low: return .yellow
        case .weak: return .gray
        }
    }
}

struct BluetoothStatus: View {
    @Environment(PhoneScanner.self) private var phone
    var body: some View {
        if let message {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.orange)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        }
    }
    private var message: String? {
        guard phone.isScanning else { return nil }
        switch phone.state {
        case .poweredOff: return "Bluetooth is off. Turn it on in Control Center."
        case .unauthorized: return "Bluetooth access denied. Enable it in Settings › FieldScan."
        case .unsupported: return "This device doesn't support Bluetooth LE."
        default: return nil
        }
    }
}
