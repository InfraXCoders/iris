import Foundation
import CoreLocation
import MapKit
import RecceKit

/// Place names from GPS (Apple's geocoder: free, needs internet) and opening a spot in Maps (as on Android).
enum Places {
    /// "Hauz Khas, New Delhi" for a position, or nil when it can't be looked up (offline).
    static func name(latitude: Double, longitude: Double) async -> String? {
        let placemarks = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: latitude, longitude: longitude))
        guard let p = placemarks?.first else { return nil }
        return PlaceName.format(feature: p.name, subLocality: p.subLocality, locality: p.locality,
                                subAdmin: p.subAdministrativeArea, admin: p.administrativeArea, country: p.country)
    }

    /// Opens the spot in Maps with directions to it.
    static func openInMaps(latitude: Double, longitude: Double, label: String) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)))
        item.name = label
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}
