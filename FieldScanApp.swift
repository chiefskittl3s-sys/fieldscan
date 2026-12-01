import SwiftUI

@main
struct FieldScanApp: App {
    @State private var location: LocationTracker
    @State private var engine: DetectionEngine
    @State private var phone: PhoneScanner

    init() {
        let loc = LocationTracker()
        let eng = DetectionEngine(location: loc)
        _location = State(initialValue: loc)
        _engine = State(initialValue: eng)
        _phone = State(initialValue: PhoneScanner(engine: eng))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(engine)
                .environment(phone)
                .environment(location)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

enum Theme {
    static let accent = Color(red: 1.0, green: 0.18, blue: 0.53)
    static let background = Color(red: 0.04, green: 0.05, blue: 0.07)
    static let card = Color.white.opacity(0.06)
}
