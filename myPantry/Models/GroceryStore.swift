import Foundation
import SwiftData
import CoreLocation

/// A place the user shops. Arriving here triggers a reminder about low items.
@Model
final class GroceryStore {
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double
    /// Geofence radius in meters.
    var radius: Double
    var remindersEnabled: Bool
    /// Last time an arrival reminder fired here, used to avoid repeat alerts.
    var lastRemindedAt: Date?
    /// Stable identifier used for location monitoring.
    var monitorID: String
    /// Items assigned to this store specifically.
    var items: [PantryItem] = []

    init(name: String, address: String, coordinate: CLLocationCoordinate2D, radius: Double = 150, remindersEnabled: Bool = true) {
        self.name = name
        self.address = address
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
        self.radius = radius
        self.remindersEnabled = remindersEnabled
        self.monitorID = UUID().uuidString
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}
