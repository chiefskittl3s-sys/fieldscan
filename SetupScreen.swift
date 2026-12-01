import SwiftUI

struct SetupScreen: View {
    @Environment(DetectionEngine.self) private var engine
    @AppStorage("alertsEnabled") private var alertsEnabled = true
    @AppStorage("soundEnabled") private var soundEnabled = true
    @AppStorage("hideApple") private var hideApple = false
    @AppStorage("alertMinScore") private var alertMinScore = 50
    @State private var newKeyword = ""
    @State private var exportURLs: [URL] = []
    @State private var exportError: String?
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Alert at", selection: $alertMinScore) {
                        Text("Low (25+)").tag(25)
                        Text("Medium (50+)").tag(50)
                        Text("High (75+)").tag(75)
                    }
                    Toggle("Banner + haptic alerts", isOn: $alertsEnabled)
                    Toggle("Alert sound", isOn: $soundEnabled).disabled(!alertsEnabled)
                    Toggle("Hide unflagged Apple devices", isOn: $hideApple)
                } header: {
                    Text("Alerts & display")
                } footer: {
                    Text("A single weak clue scores low; several independent clues push a device to High.")
                }

                Section {
                    HStack {
                        TextField("Name, company, hex…", text: $newKeyword)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit(add)
                        Button("Add", action: add).disabled(newKeyword.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    ForEach(engine.watchlist, id: \.self) { Label($0, systemImage: "star.fill") }
                        .onDelete { engine.removeKeywords(at: $0) }
                } header: {
                    Text("Watchlist")
                }

                if !engine.muted.isEmpty {
                    Section("Muted") {
                        ForEach(Array(engine.muted).sorted(), id: \.self) { id in
                            HStack {
                                Text(engine.sighting(id)?.displayName ?? id).lineLimit(1)
                                Spacer()
                                Button("Unmute") { engine.toggleMute(id) }
                            }
                        }
                    }
                }

                Section("Session") {
                    LabeledContent("Started", value: engine.sessionStart.formatted(date: .omitted, time: .shortened))
                    LabeledContent("Devices logged", value: "\(engine.sightings.count)")
                    LabeledContent("Flagged", value: "\(engine.sightings.filter { $0.isFlagged }.count)")
                    Button("Prepare CSV + JSON export") {
                        do { exportURLs = try Exporter.write(engine.sightings) }
                        catch { exportError = error.localizedDescription }
                    }
                    .disabled(engine.sightings.isEmpty)
                    if !exportURLs.isEmpty {
                        ShareLink(items: exportURLs) { Label("Share export", systemImage: "square.and.arrow.up") }
                    }
                    if let exportError { Text(exportError).foregroundStyle(.red).font(.caption) }
                    Button("Clear session", role: .destructive) { confirmClear = true }
                }

                Section("About detection") {
                    Text("\(SignatureData.rules.count) Bluetooth signature rules from open-source detector research. Unflagged devices disappear after 10 minutes; flagged ones stay for the session.")
                        .font(.footnote)
                    Text("iPhone apps can only see Bluetooth LE, only while open. Apple blocks Wi-Fi scanning and hides MAC addresses and some of its own broadcasts (like AirTags), so Flock cameras' Wi-Fi, fleet routers and AirTags aren't visible.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Setup")
            .confirmationDialog("Clear all logged devices?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear", role: .destructive) { engine.clear(); exportURLs = [] }
            }
        }
    }

    private func add() {
        engine.addKeyword(newKeyword)
        newKeyword = ""
    }
}
