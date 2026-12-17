import SwiftUI
import CoreLocation
import RecceKit
#if os(iOS)
import UIKit
import CoreMotion
#endif

/// What this device's camera and sensors offer, for checking framing and the sun (as on Android). Share it with the
/// developer when something doesn't work on a particular phone.
struct PhoneInfoView: View {
    @StateObject private var camera = CameraController()
    @State private var started = false

    var body: some View {
        let rows = Self.rows(camera)
        List {
            ForEach(rows, id: \.title) { section in
                Section(section.title) {
                    ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                        LabeledContent(item.0) { Text(item.1).font(Theme.number(13)).foregroundStyle(Theme.text).multilineTextAlignment(.trailing) }
                    }
                }
            }
            #if os(iOS)
            Section {
                NavigationLink { CalibrateView() } label: {
                    Label(camera.fovSource == .manual ? "Calibrated: measure again" : "Calibrate phone camera", systemImage: "ruler")
                }
            } footer: {
                Text("Frame lines use the angle the camera reports, which is approximate. Measuring it makes them exact for this phone.")
            }
            #endif
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Phone info")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: Self.text(rows)) { Image(systemName: "square.and.arrow.up") }
            }
        }
        .task {
            guard !started else { return }
            started = true
            await camera.start()
            camera.stop()
        }
    }

    struct Section_: Identifiable { let title: String; let items: [(String, String)]; var id: String { title } }

    @MainActor
    static func rows(_ c: CameraController) -> [Section_] {
        let info = Bundle.main.infoDictionary
        var device: [(String, String)] = []
        #if os(iOS)
        device.append(("Model", modelIdentifier()))
        device.append(("iOS", UIDevice.current.systemVersion))
        #else
        device.append(("macOS", ProcessInfo.processInfo.operatingSystemVersionString))
        #endif
        device.append(("App", "v\(info?["CFBundleShortVersionString"] as? String ?? "?") · build \(info?["CFBundleVersion"] as? String ?? "?")"))

        var cam: [(String, String)] = []
        switch c.status {
        case .running, .idle where !c.deviceName.isEmpty:
            cam.append(("Camera", c.deviceName))
            cam.append(("Lenses", c.lensStops.map { "\($0.name) \(String(format: "%g", $0.zoom))×" }.joined(separator: ", ")))
            cam.append(("Picture", String(format: "%.3f : 1 (long / short)", c.formatAspect)))
            cam.append(("Reported angle", c.reportedFov.map { String(format: "%.1f° across the long side", $0) } ?? "none"))
            cam.append(("Angle in use", String(format: "%.1f° · %@", c.baseLongSideFov, c.fovSource.short)))
            cam.append(("Zoom", String(format: "%.1f× – %.1f×", c.minZoom, c.maxZoom)))
            cam.append(("Manual exposure", c.customExposureSupported ? String(format: "yes · ISO %.0f–%.0f", c.isoRange.lowerBound, c.isoRange.upperBound) : "no"))
            cam.append(("Lens aperture", String(format: "f/%.1f", c.lensAperture)))
        case .denied:
            cam.append(("Camera", "access is off (Settings › Privacy › Camera)"))
        case .unavailable(let why):
            cam.append(("Camera", why))
        default:
            cam.append(("Camera", "reading…"))
        }

        var sensors: [(String, String)] = []
        #if os(iOS)
        let m = CMMotionManager()
        sensors.append(("Rotation (gyro + compass)", m.isDeviceMotionAvailable ? "yes" : "no: the sun can't be placed on the picture"))
        sensors.append(("Gyroscope", m.isGyroAvailable ? "yes" : "no"))
        sensors.append(("Compass", m.isMagnetometerAvailable ? "yes" : "no"))
        let frames = CMMotionManager.availableAttitudeReferenceFrames()
        sensors.append(("True north", frames.contains(.xTrueNorthZVertical) ? "yes (with location)" : "magnetic north only"))
        #endif
        let auth = CLLocationManager().authorizationStatus
        let location: String
        switch auth {
        case .authorizedAlways, .authorizedWhenInUse: location = "allowed"
        case .denied, .restricted: location = "off (Settings › Privacy › Location)"
        default: location = "not asked yet"
        }
        sensors.append(("Location", location))
        return [Section_(title: "Device", items: device), Section_(title: "Camera", items: cam), Section_(title: "Sensors", items: sensors)]
    }

    static func text(_ rows: [Section_]) -> String {
        "BMPCC Control · Phone info\n" + rows.map { s in
            "\n\(s.title.uppercased())\n" + s.items.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
        }.joined(separator: "\n")
    }

    #if os(iOS)
    /// "iPhone12,8" (iPhone SE 2nd generation) and similar.
    static func modelIdentifier() -> String {
        var info = utsname()
        uname(&info)
        let id = withUnsafeBytes(of: &info.machine) { raw in String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self) }
        return "\(UIDevice.current.model) · \(id)"
    }
    #endif
}
