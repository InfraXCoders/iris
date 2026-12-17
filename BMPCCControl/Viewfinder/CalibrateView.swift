#if os(iOS)
import SwiftUI
import RecceKit

/// Measures this phone's real angle of view (as on Android). Put a flat object of known width (a door, a table, tape
/// between two marks) square to the phone at a measured distance, drag the two red lines onto its edges, enter the
/// width and distance, and save. Frame lines everywhere then use the measured angle (no more "≈").
struct CalibrateView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var camera = CameraController()
    @State private var left: CGFloat = -1
    @State private var right: CGFloat = -1
    @State private var widthText = ""
    @State private var distanceText = ""
    @State private var editing: Field?
    @State private var draft = ""
    @State private var saved: String?

    private enum Field: String, Identifiable { case width, distance; var id: String { rawValue } }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            // Portrait: the screen's width shows part of the camera picture's short side (the picture fills the screen).
            let video = Monitor.aspectFill(contentAspect: 1 / camera.formatAspect, width: Double(w), height: Double(h))
            let fraction = video.width > 0 && left >= 0 ? Double(abs(right - left)) / video.width : 0
            let longFov = measuredLongFov(fraction: fraction)
            ZStack {
                Color.black
                CameraPreview(controller: camera)
                // The two edge lines.
                Canvas { ctx, size in
                    for x in [left, right] where x >= 0 {
                        var p = Path(); p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                        ctx.stroke(p, with: .color(Theme.accent), lineWidth: 3)
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 12, y: size.height / 2 - 12, width: 24, height: 24)), with: .color(Theme.accent))
                    }
                    if left >= 0 {
                        var p = Path()
                        p.move(to: CGPoint(x: min(left, right), y: size.height / 2)); p.addLine(to: CGPoint(x: max(left, right), y: size.height / 2))
                        ctx.stroke(p, with: .color(.white.opacity(0.8)), lineWidth: 1.5)
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    let x = min(max(v.location.x, 0), w)
                    if abs(x - left) <= abs(x - right) { left = x } else { right = x }
                    saved = nil
                })

                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 40)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .buttonStyle(.plain).foregroundStyle(.white).accessibilityLabel("Back")
                        Text("Calibrate phone camera").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.horizontal, 14).padding(.top, 6)
                    Spacer()
                    panel(fraction: fraction, longFov: longFov)
                }
            }
            .onAppear { if left < 0 { left = w * 0.3; right = w * 0.7 } }
        }
        .ignoresSafeArea(edges: .horizontal)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
        .task { await camera.start() }
        .onDisappear { camera.stop() }
        .alert(editing == .width ? "Object width (cm)" : "Distance from the phone (m)",
               isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField(editing == .width ? "cm" : "m", text: $draft).keyboardType(.decimalPad)
            Button("OK") {
                let v = draft.replacingOccurrences(of: ",", with: ".")
                if editing == .width { widthText = v } else { distanceText = v }
                saved = nil
                editing = nil
            }
            Button("Cancel", role: .cancel) { editing = nil }
        }
    }

    /// The measured angle across the picture's long side at zoom 1 (nil until everything is entered).
    private func measuredLongFov(fraction: Double) -> Double? {
        guard let wCm = Double(widthText), let d = Double(distanceText),
              let shortFov = Calibration.fov(objectWidthM: wCm / 100, distanceM: d, fraction: fraction) else { return nil }
        let atZoom = Calibration.otherSide(shortFov, ratio: camera.formatAspect)
        // The picture is shown at the camera's current zoom: the angle at zoom 1 is wider by that factor in tan.
        return Optics.fov(fromHalfTan: Optics.halfTan(atZoom) * max(camera.zoom, 1))
    }

    private func panel(fraction: Double, longFov: Double?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Place a flat object of known width square to the phone (a door, a table edge, tape between two marks). Measure from the phone to the object. Drag the red lines onto its left and right edges.")
                .font(.footnote).foregroundStyle(Theme.text)
            Text("Best: 2–5 m away, object across at least half the screen, phone level.")
                .font(.caption).foregroundStyle(Theme.secondary)
            HStack(spacing: 10) {
                valueBox("Object width", widthText.isEmpty ? nil : "\(widthText) cm") { draft = widthText; editing = .width }
                valueBox("Distance", distanceText.isEmpty ? nil : "\(distanceText) m") { draft = distanceText; editing = .distance }
            }
            Text(String(format: "Lines: %.0f%% of the camera picture's width", fraction * 100)).font(.caption).foregroundStyle(Theme.secondary)
            Text(resultText(longFov)).font(Theme.number(13, .semibold)).foregroundStyle(Theme.text)
            Text(camera.fovSource == .manual
                 ? String(format: "Your calibration is in use: %.1f° (overrides the reported figure).", camera.baseLongSideFov)
                 : "Optional. Without it the app uses the angle the camera reports (approximate).")
                .font(.caption).foregroundStyle(Theme.secondary)
            if let saved { Text(saved).font(.caption.weight(.semibold)).foregroundStyle(Color(red: 0.24, green: 0.86, blue: 0.52)) }
            HStack(spacing: 10) {
                Button {
                    camera.saveCalibration(nil)
                    saved = "Calibration removed: using the reported figure."
                } label: {
                    Text("Use automatic").font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 46)
                        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(Theme.text)
                }
                Button {
                    guard let f = longFov else { saved = "Enter the width and distance, and put the lines on the object's edges."; return }
                    // Sanity limits: phone lenses are roughly 40–140° across the long side (main to ultra-wide).
                    if (40...140).contains(f) {
                        camera.saveCalibration(f)
                        saved = String(format: "Saved: %.1f°. Frame lines now use it.", f)
                    } else {
                        saved = String(format: "%.0f° looks wrong for a phone camera; check the width (cm), distance (m) and lines.", f)
                    }
                } label: {
                    Text("Save").font(.system(size: 15, weight: .bold)).frame(maxWidth: .infinity).frame(height: 46)
                        .background(longFov != nil ? Theme.accent : Theme.raised, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
        .padding(14)
        .background(Theme.surface.opacity(0.96), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.hairline, lineWidth: 1))
        .padding(.horizontal, 12).padding(.bottom, 12)
    }

    private func resultText(_ longFov: Double?) -> String {
        guard !widthText.isEmpty, !distanceText.isEmpty else { return "Tap Object width and Distance to enter them." }
        guard let f = longFov else { return "Move the lines apart, onto the object's edges." }
        if let r = camera.reportedFov {
            return String(format: "Measured %.1f° · camera reports %.1f° (frame lines %+.1f%%)", f, r, Calibration.errorPercent(reported: r, measured: f))
        }
        return String(format: "Measured %.1f° (the camera doesn't report its angle)", f)
    }

    private func valueBox(_ label: String, _ value: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(Theme.secondary)
                Text(value ?? "Tap to enter").font(Theme.number(16, .semibold)).foregroundStyle(value == nil ? Theme.accent : Theme.text)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(value == nil ? Theme.accent : Color.white.opacity(0.14), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
#endif
