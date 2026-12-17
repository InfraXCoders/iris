import SwiftUI
import SwiftData
import MapKit
import RecceKit

/// Every recce with a GPS position on a map (as on Android). Tap a pin for the recce, then open it or get directions.
struct RecceMapView: View {
    var focusSessionId: String?
    @Query(sort: \RecceSession.modified, order: .reverse) private var sessions: [RecceSession]
    @State private var selected: String?
    @State private var position: MapCameraPosition = .automatic

    private var located: [RecceSession] { sessions.filter { $0.latitude != nil && $0.longitude != nil } }

    var body: some View {
        ZStack(alignment: .bottom) {
            Map(position: $position, selection: $selected) {
                ForEach(located) { s in
                    Marker(s.projectName, systemImage: "viewfinder",
                           coordinate: CLLocationCoordinate2D(latitude: s.latitude ?? 0, longitude: s.longitude ?? 0))
                        .tint(Theme.accent)
                        .tag(s.id)
                }
            }
            .mapStyle(.standard(elevation: .realistic))
            if located.isEmpty {
                Text("No recces with a location yet. In a recce, tap “Use my location”.")
                    .font(.callout).foregroundStyle(Theme.text).multilineTextAlignment(.center)
                    .padding(14).card(14).padding(24)
                    .frame(maxHeight: .infinity)
            }
            if let s = located.first(where: { $0.id == selected }) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.projectName).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.text)
                    Text("\(s.locationName) · \(s.date.formatted(date: .abbreviated, time: .omitted)) · \(s.scenes.count) scene(s), \(s.shotCount) shot(s)")
                        .font(.caption).foregroundStyle(Theme.secondary)
                    HStack(spacing: 8) {
                        NavigationLink { SessionDetailView(session: s) } label: {
                            Text("Open recce").font(.system(size: 14, weight: .semibold)).padding(.horizontal, 14).frame(height: 36)
                                .background(Theme.accent, in: Capsule()).foregroundStyle(.white)
                        }
                        Button {
                            if let lat = s.latitude, let lon = s.longitude { Places.openInMaps(latitude: lat, longitude: lon, label: s.projectName) }
                        } label: {
                            Text("Directions").font(.system(size: 14, weight: .medium)).padding(.horizontal, 14).frame(height: 36)
                                .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1)).foregroundStyle(Theme.text)
                        }
                        Button { selected = nil } label: {
                            Text("Close").font(.system(size: 14, weight: .medium)).padding(.horizontal, 14).frame(height: 36).foregroundStyle(Theme.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Theme.surface.opacity(0.96), in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.hairline, lineWidth: 1))
                .padding(12)
            }
        }
        .navigationTitle("Recce map")
        .onAppear {
            guard let id = focusSessionId, let s = located.first(where: { $0.id == id }), let lat = s.latitude, let lon = s.longitude else { return }
            selected = id
            position = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                                                  latitudinalMeters: 1500, longitudinalMeters: 1500))
        }
    }
}
