import MapKit
import SwiftUI
import VAUDesignSystem
import VAUMapEngine

/// Only entrances have geographic coordinates. Rooms use the surveyed floor plans.
struct CampusOverviewMap: View {
    @Environment(\.vauPalette) private var palette
    let controller: CampusMapController

    var body: some View {
        let campus = controller.currentCampusInfo
        let center = CLLocationCoordinate2D(latitude: campus.latitude, longitude: campus.longitude)
        Map(initialPosition: .camera(MapCamera(centerCoordinate: center, distance: 560, pitch: 24))) {
            ForEach(controller.currentGates) { gate in
                Annotation(gate.shortName, coordinate: .init(latitude: gate.latitude, longitude: gate.longitude)) {
                    Button {
                        controller.select(.gate(gate))
                    } label: {
                        Image(systemName: "door.left.hand.open")
                            .font(.headline)
                            .foregroundStyle(palette.onAccent)
                            .frame(width: 44, height: 44)
                            .background(palette.accentBlue, in: Circle())
                            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                            .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(gate.name)
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .mapControls { MapScaleView() }
    }
}
