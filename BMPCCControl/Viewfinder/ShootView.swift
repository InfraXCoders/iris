import SwiftUI
import RecceKit

/// Shoot mode: Connect while no camera is connected, then live control (as on Android).
struct ShootEntryView: View {
    @ObservedObject private var link = CameraLink.shared
    var body: some View {
        Group {
            if link.isConnected { ShootView() } else { ConnectView() }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Connect

/// Finds Blackmagic cameras over Bluetooth and connects; iOS asks for the camera's PIN when pairing.
struct ConnectView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var link = CameraLink.shared
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { link.stopScan(); dismiss() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 40)
                        .background(Theme.surface, in: Circle())
                }
                .buttonStyle(.plain).foregroundStyle(Theme.text).accessibilityLabel("Back")
                Text("Connect camera").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.text)
                Spacer()
            }
            .padding(.top, 8)

            ZStack {
                Circle().stroke(Color.white.opacity(0.85), lineWidth: 1).frame(width: 170, height: 170)
                Circle().stroke(Color.white.opacity(0.18), lineWidth: 1).frame(width: 110, height: 110)
                if link.phase != .idle {
                    Circle().stroke(Theme.accent, lineWidth: 2).frame(width: 170, height: 170)
                        .scaleEffect(pulse ? 1 : 0.35).opacity(pulse ? 0 : 1)
                        .animation(.linear(duration: 1.6).repeatForever(autoreverses: false), value: pulse)
                }
                Text("BLE").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 58, height: 58).background(Theme.accent, in: Circle())
            }
            .padding(.top, 24)
            .onAppear { pulse = true }

            Text(statusText).font(.subheadline).foregroundStyle(Theme.secondary).multilineTextAlignment(.center).padding(.top, 14)
            if let e = link.error {
                Text(e).font(.footnote).foregroundStyle(Theme.amber).multilineTextAlignment(.center).padding(.top, 6)
            }

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(link.found) { f in
                        let busy = link.connectingId == f.id
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                                Text(busy ? link.phase.label : Self.signal(f.rssi)).font(.caption).foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                            if busy { ProgressView().tint(.white) } else {
                                Button { link.connect(f.id) } label: {
                                    Text("Connect").font(.system(size: 14, weight: .semibold)).padding(.horizontal, 14).frame(height: 34)
                                        .background(Theme.accent, in: Capsule()).foregroundStyle(.white)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(14).card()
                    }
                }
                .padding(.top, 18)
            }

            Text("Turn on Bluetooth on the camera (Settings › Setup › Bluetooth) and keep it close. The first time, type the 6-digit PIN the camera shows when your iPhone asks.")
                .font(.caption).foregroundStyle(Theme.secondary).padding(.bottom, 10)
            Button {
                if link.phase == .scanning { link.stopScan() } else { link.startScan() }
            } label: {
                Text(link.phase == .scanning ? "Stop" : "Search again").font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity).frame(height: 50)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.hairline, lineWidth: 1))
                    .foregroundStyle(Theme.text)
            }
            .buttonStyle(.plain)
            .disabled(link.phase != .idle && link.phase != .scanning)
        }
        .padding(.horizontal, 16).padding(.bottom, 12)
        .background(Theme.background.ignoresSafeArea())
        .onAppear { if !link.isConnected && link.phase == .idle { link.startScan() } }
        .onDisappear { if link.phase == .scanning { link.stopScan() } }
    }

    private var statusText: String {
        switch link.phase {
        case .scanning: return "Searching for cameras…"
        case .idle: return link.found.isEmpty ? "No camera found yet." : "Tap Connect on your camera."
        default: return link.phase.label
        }
    }

    static func signal(_ rssi: Int) -> String {
        if rssi == 0 { return "Paired before" }
        if rssi > -60 { return "Strong signal" }
        if rssi > -78 { return "Medium signal" }
        return "Weak signal · move closer"
    }
}

// MARK: - Shoot

private enum Setting: String, CaseIterable, Identifiable {
    case fps = "FPS", shutter = "SHTR", iris = "IRIS", iso = "ISO", wb = "WB", nd = "ND"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fps: return "Frame rate"
        case .shutter: return "Shutter angle"
        case .iris: return "Iris (f-stop)"
        case .iso: return "ISO"
        case .wb: return "White balance (K)"
        case .nd: return "ND filter (stops)"
        }
    }
    var steps: [Double] {
        switch self {
        case .fps: return [24, 25, 30, 48, 50, 60]
        case .shutter: return [11.2, 15, 22.5, 45, 60, 90, 120, 144, 172.8, 180, 216, 270, 324, 360]
        case .iris: return [1.4, 1.8, 2, 2.8, 4, 5.6, 8, 11, 16, 22]
        case .iso: return [100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000, 12800, 25600]
        case .wb: return [2500, 2800, 3200, 3600, 4000, 4500, 5000, 5600, 6000, 6500, 7500, 8000, 10000]
        case .nd: return [0, 2, 4, 6]
        }
    }
    @MainActor func current(_ l: CameraLink) -> Double? {
        switch self {
        case .fps: return l.fps.map(Double.init)
        case .shutter: return l.shutterAngle
        case .iris: return l.fNumber.map { ($0 * 10).rounded() / 10 }
        case .iso: return l.iso.map(Double.init)
        case .wb: return l.whiteBalance.map(Double.init)
        case .nd: return l.ndStops
        }
    }
    func text(_ v: Double?) -> String {
        guard let v else { return "—" }
        if self == .nd && v < 0.5 { return "CLR" }
        return v.rounded() == v ? "\(Int(v))" : String(format: "%g", v)
    }
    /// False when the camera can't take it yet (frame rate before its format is known).
    @MainActor func send(_ v: Double, _ l: CameraLink) -> Bool {
        switch self {
        case .fps: return l.sendFps(Int(v.rounded()))
        case .shutter: l.sendShutterAngle(v)
        case .iris: l.sendAperture(v)
        case .iso: l.sendIso(Int(v.rounded()))
        case .wb: l.sendWhiteBalance(Int(v.rounded()))
        case .nd: l.sendNd(v)
        }
        return true
    }
}

/// Live control of the connected camera: record, timecode, and FPS / shutter / iris / ISO / WB / ND with a slider.
/// The phone's own camera shows behind as a framing aid (the camera's picture can't be sent over Bluetooth).
struct ShootView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var link = CameraLink.shared
    @StateObject private var phone = CameraController()
    @AppStorage("shoot.phoneView") private var phoneView = true
    @AppStorage("shoot.grid") private var grid = true
    @State private var selected: Setting? = .iso
    @State private var position: Double = 0
    @State private var menu = false
    @State private var note: String?

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            ZStack {
                LinearGradient(colors: [Color(red: 0.16, green: 0.12, blue: 0.11), Theme.background], startPoint: .top, endPoint: .bottom)
                if phoneView { CameraPreview(controller: phone) }
                if grid {
                    Canvas { ctx, size in
                        var p = Path()
                        for i in 1...2 {
                            let x = size.width * CGFloat(i) / 3, y = size.height * CGFloat(i) / 3
                            p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                            p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                        }
                        ctx.stroke(p, with: .color(.white.opacity(0.28)), lineWidth: 1)
                    }
                    .allowsHitTesting(false)
                }
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom).frame(height: 140)
                    Spacer()
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom).frame(height: 220)
                }
                .allowsHitTesting(false)

                VStack(spacing: 8) {
                    topBar
                    if phoneView { Text("PHONE VIEW").font(Theme.caps(9)).tracking(1.5).foregroundStyle(.white.opacity(0.55)) }
                    if let note { Text(note).hudChip() }
                    Spacer()
                    if landscape {
                        HStack(alignment: .bottom, spacing: 12) {
                            VStack(alignment: .leading, spacing: 10) {
                                if let s = selected { panel(s).frame(maxWidth: 380) }
                                HStack(spacing: 8) { settingButtons }
                            }
                            Spacer()
                        }
                        .padding(.trailing, 110)
                    } else {
                        if let s = selected { panel(s).padding(.trailing, 64) }
                        HStack {
                            menuButton
                            Spacer()
                            recordButton
                            Spacer()
                            lutMenu
                        }
                        .padding(.horizontal, 20).padding(.top, 14)
                    }
                }
                .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 14)

                if landscape {
                    HStack {
                        Spacer()
                        VStack(spacing: 16) { menuButton; recordButton; lutMenu }.padding(.trailing, 18)
                    }
                } else {
                    HStack {
                        Spacer()
                        VStack(spacing: 8) { settingButtons }.padding(.trailing, 10).padding(.bottom, 120)
                    }
                }
            }
        }
        .ignoresSafeArea(edges: .horizontal)
        .preferredColorScheme(.dark)
        .task(id: phoneView) { if phoneView { await phone.start() } else { phone.stop() } }
        .onDisappear { phone.stop() }
        .onChange(of: selected) { _, s in if let s { position = Self.index(s, link) } }
        .onChange(of: note) { _, n in
            guard let n else { return }
            Task { try? await Task.sleep(nanoseconds: 2_500_000_000); if note == n { note = nil } }
        }
        .onAppear { if let s = selected { position = Self.index(s, link) } }
        .sheet(isPresented: $menu) { shootMenu.presentationDetents([.medium, .large]) }
    }

    @MainActor private static func index(_ s: Setting, _ l: CameraLink) -> Double {
        let steps = s.steps
        guard let c = s.current(l) else { return Double(steps.count / 2) }
        return Double(steps.indices.min { abs(steps[$0] - c) < abs(steps[$1] - c) } ?? 0)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).frame(width: 38, height: 38)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain).foregroundStyle(.white).accessibilityLabel("Close")
            HStack(spacing: 6) {
                Circle().fill(link.recording ? Color.white : Color(white: 0.5)).frame(width: 7, height: 7)
                Text(link.recording ? "REC" : "STBY").font(.system(size: 12, weight: .bold))
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(link.recording ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
            .foregroundStyle(.white)
            Text(link.timecode ?? "00:00:00:00").font(Theme.number(17)).tracking(1)
                .foregroundStyle(link.recording ? Theme.accentSoft : .white).frame(maxWidth: .infinity)
            Text(infoText).font(Theme.number(11, .semibold)).padding(.horizontal, 10).frame(height: 30)
                .background(.ultraThinMaterial, in: Capsule()).foregroundStyle(.white)
        }
    }

    private var infoText: String {
        var parts: [String] = []
        if let b = link.battery { parts.append("\(b)%") }
        if let r = link.resolution { parts.append(Self.formatName(r.width)) }
        if let f = link.fps { parts.append("\(f)p") }
        return parts.isEmpty ? (link.isConnected ? "Connected" : "No camera") : parts.joined(separator: " · ")
    }

    /// 6144 → "6K", using Blackmagic's names for the usual widths.
    static func formatName(_ w: Int) -> String {
        switch w {
        case 6144, 6048: return "6K"
        case 5744: return "5.7K"
        case 4096: return "4K"
        case 3840: return "UHD"
        case 3728: return "3.7K"
        case 2880: return "2.8K"
        case 2688: return "2.6K"
        case 1920: return "HD"
        default: return String(format: "%.1fK", Double(w) / 1024).replacingOccurrences(of: ".0K", with: "K")
        }
    }

    @ViewBuilder private var settingButtons: some View {
        ForEach(Setting.allCases) { s in
            let on = selected == s
            Button { selected = on ? nil : s } label: {
                VStack(spacing: 1) {
                    Text(s.rawValue).font(.system(size: 8, weight: .semibold)).opacity(0.8)
                    Text(s.text(s.current(link))).font(Theme.number(12, .bold)).lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(width: 50, height: 50)
                .background(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(on ? 0 : 0.14), lineWidth: 1))
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
    }

    private func panel(_ s: Setting) -> some View {
        let steps = s.steps
        let idx = min(max(Int(position.rounded()), 0), steps.count - 1)
        let fpsBlocked = s == .fps && !link.canSetFps
        let hint: String? = !link.isConnected ? "Connect the camera to change this."
            : fpsBlocked ? "Waiting for the camera to report its recording format."
            : s == .iris ? "Needs an electronic lens (EF / MFT with contacts)."
            : s == .nd ? "Only cameras with built-in ND filters, like the Pocket 6K Pro."
            : s.current(link) == nil ? "The camera hasn't reported this yet." : nil
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(s.title).font(.footnote).foregroundStyle(Theme.secondary)
                Spacer()
                if s == .wb || s == .iris {
                    Button("Auto") { if s == .wb { link.autoWhiteBalance() } else { link.autoAperture() } }
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent).disabled(!link.isConnected)
                }
                Text(s.text(steps[idx])).font(Theme.number(20, .bold)).foregroundStyle(Theme.text)
            }
            Slider(value: $position, in: 0...Double(steps.count - 1), step: 1, onEditingChanged: { editing in
                guard !editing else { return }
                if !s.send(steps[min(max(Int(position.rounded()), 0), steps.count - 1)], link) { note = "Frame rate: waiting for the camera's format." }
            })
            .tint(Theme.accent)
            .disabled(!link.isConnected || fpsBlocked)
            if let hint { Text(hint).font(.caption2).foregroundStyle(Theme.secondary) }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .glass(14)
    }

    private var recordButton: some View {
        Button { link.record(!link.recording) } label: {
            ZStack {
                Circle().stroke(link.isConnected ? Theme.accent : Color.white.opacity(0.5), lineWidth: 3).frame(width: 74, height: 74)
                if link.recording {
                    RoundedRectangle(cornerRadius: 6).fill(Theme.accent).frame(width: 28, height: 28)
                } else {
                    Circle().fill(link.isConnected ? Theme.accent : Theme.accent.opacity(0.5)).frame(width: 60, height: 60)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(!link.isConnected)
        .accessibilityLabel(link.recording ? "Stop recording" : "Record")
    }

    private var menuButton: some View {
        Button { menu = true } label: {
            VStack(spacing: 1) {
                Image(systemName: "line.3.horizontal").font(.system(size: 15, weight: .medium))
                Text("MENU").font(.system(size: 8, weight: .semibold))
            }
            .frame(width: 48, height: 48).background(.ultraThinMaterial, in: Circle()).foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    private var lutMenu: some View {
        Menu {
            ForEach(Bmd.Lut.allCases, id: \.self) { l in
                Button { if link.isConnected { link.sendLut(l) } else { note = "Connect the camera first." } } label: {
                    if l == link.lut { Label(l.label, systemImage: "checkmark") } else { Text(l.label) }
                }
            }
        } label: {
            VStack(spacing: 1) {
                Image(systemName: "camera.filters").font(.system(size: 15, weight: .medium))
                Text("LUT").font(.system(size: 8, weight: .semibold))
            }
            .frame(width: 48, height: 48)
            .background(link.lut != nil && link.lut != Bmd.Lut.none ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
            .foregroundStyle(.white)
        }
    }

    private var shootMenu: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading) {
                        Text("Focus").font(.footnote).foregroundStyle(Theme.secondary)
                        HStack {
                            Text("Near").font(.caption2).foregroundStyle(Theme.secondary)
                            FocusSlider(link: link)
                            Text("Far").font(.caption2).foregroundStyle(Theme.secondary)
                        }
                    }
                    HStack {
                        Button("Auto focus") { link.autoFocus() }
                        Spacer()
                        Button("Auto iris") { link.autoAperture() }
                        Spacer()
                        Button("Auto WB") { link.autoWhiteBalance() }
                    }
                    .buttonStyle(.borderless)
                } header: {
                    Text([link.cameraName, link.resolution.map { "\($0.width) × \($0.height)" }, link.fps.map { "\($0) fps" }]
                        .compactMap { $0 }.joined(separator: " · "))
                }
                Section("Screen") {
                    Toggle("Phone camera behind controls", isOn: $phoneView)
                    Toggle("Grid (thirds)", isOn: $grid)
                }
                Section {
                    Button("Back to home") { menu = false; dismiss() }
                    Button("Disconnect camera", role: .destructive) { menu = false; link.disconnect() }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Camera")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { menu = false } } }
        }
    }
}

/// Focus from near to far; sent when the finger lifts.
private struct FocusSlider: View {
    @ObservedObject var link: CameraLink
    @State private var value = 0.5
    var body: some View {
        Slider(value: $value, in: 0...1, onEditingChanged: { editing in if !editing { link.sendFocus(value) } })
            .tint(Theme.accent)
            .onAppear { value = link.focus ?? 0.5 }
    }
}
