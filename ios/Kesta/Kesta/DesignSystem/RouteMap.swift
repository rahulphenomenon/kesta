import CoreLocation
import MapKit
import SwiftUI

/// An outdoor session's route: a still, monochrome map with the line in ink, from a hollow start
/// to a filled finish.
struct RouteMap: View {
    let route: [CLLocationCoordinate2D]
    var distanceMeters: Double?

    var body: some View {
        Map(initialPosition: .rect(Self.region(for: route)), interactionModes: []) {
            MapPolyline(coordinates: route)
                .stroke(KestaColor.ink, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            if let start = route.first {
                Annotation("Start", coordinate: start, anchor: .center) {
                    Circle().strokeBorder(KestaColor.ink, lineWidth: 3).background(Circle().fill(KestaColor.ground)).frame(width: 14, height: 14)
                }
                .annotationTitles(.hidden)
            }
            if let end = route.last {
                Annotation("Finish", coordinate: end, anchor: .center) {
                    Circle().fill(KestaColor.ink).overlay(Circle().strokeBorder(KestaColor.ground, lineWidth: 2)).frame(width: 14, height: 14)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
        // The map is a backdrop for the line: no colour of its own.
        .saturation(0)
        .frame(height: 220)
        .clipShape(.rect(cornerRadius: Radius.card))
        .accessibilityElement()
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: Text {
        if let distanceMeters {
            let distance = RouteFormat.distance(distanceMeters)
            return Text("Route map, \(distance.value) \(Text(distance.unit))")
        }
        return Text("Route map")
    }

    /// The route's bounds with a margin, and never tighter than a few hundred metres.
    static func region(for route: [CLLocationCoordinate2D]) -> MKMapRect {
        let points = route.map(MKMapPoint.init)
        guard let first = points.first else { return .world }
        var rect = MKMapRect(origin: first, size: MKMapSize(width: 0, height: 0))
        for point in points.dropFirst() {
            rect = rect.union(MKMapRect(origin: point, size: MKMapSize(width: 0, height: 0)))
        }
        let minimum = 400 * MKMapPointsPerMeterAtLatitude(first.coordinate.latitude)
        let width = max(rect.size.width, minimum)
        let height = max(rect.size.height, minimum)
        let padded = MKMapRect(x: rect.midX - width * 0.65, y: rect.midY - height * 0.65, width: width * 1.3, height: height * 1.3)
        return padded
    }
}

#Preview {
    let loop = (0..<40).map { index -> CLLocationCoordinate2D in
        let angle = Double(index) / 40 * 2 * .pi
        return CLLocationCoordinate2D(latitude: 37.7694 + 0.004 * sin(angle), longitude: -122.4862 + 0.007 * cos(angle))
    }
    RouteMap(route: loop, distanceMeters: 3420)
        .padding()
        .background(KestaColor.ground)
}
