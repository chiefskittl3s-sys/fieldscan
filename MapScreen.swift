import SwiftUI
import MapKit

struct MapScreen: View {
    @Environment(DetectionEngine.self) private var engine
    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)

    private var pins: [Sighting] {
        engine.sightings.filter { $0.isFlagged && ($0.bestCoordinate != nil || $0.drone?.coordinate != nil) }
    }
    private var drones: [Sighting] { pins.filter { $0.drone?.coordinate != nil } }
    private var others: [Sighting] { pins.filter { $0.drone?.coordinate == nil } }
    private var pilots: [Sighting] { drones.filter { $0.drone?.operatorCoordinate != nil } }

    var body: some View {
        NavigationStack {
            Map(position: $position) {
                UserAnnotation()
                ForEach(others) { s in
                    Marker(s.label, systemImage: s.category.symbol, coordinate: s.bestCoordinate!)
                        .tint(s.category.color)
                }
                ForEach(drones) { s in
                    Marker(s.drone?.uasID ?? "Drone", systemImage: "airplane", coordinate: s.drone!.coordinate!)
                        .tint(.yellow)
                }
                ForEach(pilots) { s in
                    Marker("Pilot", systemImage: "person.fill", coordinate: s.drone!.operatorCoordinate!)
                        .tint(.orange)
                }
            }
            .mapControls {
                MapUserLocationButton()
                MapCompass()
            }
            .overlay(alignment: .bottom) {
                Text(pins.isEmpty
                     ? "Flagged devices are pinned where their signal was strongest."
                     : "\(pins.count) flagged · pinned where signal peaked (drones at reported position)")
                    .font(.caption)
                    .padding(10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 12)
            }
            .navigationTitle("Map")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
