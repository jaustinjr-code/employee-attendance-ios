import MapKit
import SwiftUI

/// A map of the worksite: a marker at its center and a circle for the geofence radius (W10). It is a
/// preview, not a navigator, so it takes no gestures (they would fight the screen's scrolling).
///
/// Rendering needs MapKit and network tiles, so it is not covered by automation: only its presence is.
struct WorkLocationMapView: View {
    let name: String
    let coordinate: CLLocationCoordinate2D
    let radiusMeters: Double

    var body: some View {
        Map(initialPosition: .region(region), interactionModes: []) {
            Marker(name, coordinate: coordinate)
                .tint(Theme.Palette.accent)
            MapCircle(center: coordinate, radius: radiusMeters)
                .foregroundStyle(Theme.Palette.accent.opacity(0.2))
                .stroke(Theme.Palette.accent, lineWidth: 2)
        }
        .frame(height: Theme.Size.mapHeight)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(LocalizedStringResource("location.detail.map.accessibilityLabel")))
        .accessibilityIdentifier(AccessibilityID.Location.detailMap)
    }

    /// Frames the radius with room around it.
    private var region: MKCoordinateRegion {
        let span = max(radiusMeters * 4, 200)
        return MKCoordinateRegion(center: coordinate, latitudinalMeters: span, longitudinalMeters: span)
    }
}

#Preview("Light") {
    WorkLocationMapView(
        name: "Downtown Office",
        coordinate: CLLocationCoordinate2D(latitude: 37.7749, longitude: -122.4194),
        radiusMeters: 150
    )
    .padding()
}

#Preview("Dark") {
    WorkLocationMapView(
        name: "Downtown Office",
        coordinate: CLLocationCoordinate2D(latitude: 37.7749, longitude: -122.4194),
        radiusMeters: 150
    )
    .padding()
    .preferredColorScheme(.dark)
}
