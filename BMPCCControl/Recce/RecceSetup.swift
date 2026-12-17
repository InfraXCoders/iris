import SwiftUI
import RecceKit

/// A saved camera + recording mode + lens + focal length + frame (Android's Kit), picked from the setup sheet.
struct RecceKitChoice: Codable, Hashable, Identifiable {
    var name: String
    var cameraId: String
    var modeId: String
    var lensId: String
    var focal: Double
    var aspect: String
    var id: String { name }
}

/// Saved kits, kept as JSON in the app's settings.
enum KitStore {
    static func load() -> [RecceKitChoice] {
        guard let data = UserDefaults.standard.data(forKey: Prefs.kits),
              let list = try? JSONDecoder().decode([RecceKitChoice].self, from: data) else { return [] }
        return list
    }

    static func save(_ list: [RecceKitChoice]) {
        if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: Prefs.kits) }
    }

    static func add(_ k: RecceKitChoice) {
        var clean = k
        clean.name = k.name.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        if clean.name.isEmpty { clean.name = "Kit" }
        save(load().filter { $0.name != clean.name } + [clean])
    }

    static func remove(_ name: String) { save(load().filter { $0.name != name }) }
}

/// What the setup sheet decides: camera + recording mode, lens (the set member at `focal`), focal length and frame.
struct RecceChoice: Equatable {
    var camera: CameraProfile
    var modeId: String
    var lens: LensProfile
    var focal: Double
    var aspect: String

    /// Applies the choice to a shot (Setup from the viewfinder, or a new quick recce).
    func apply(to shot: RecceShot) {
        if shot.cameraId != camera.id { shot.apply(camera: camera) }
        shot.sensorModeId = modeId
        if shot.lensId != lens.id { shot.apply(lens: lens) }
        shot.focalLength = ShotPresets.focalText(focal)
        shot.aspectRatio = aspect
        shot.touch()
    }

    /// Remembered as the starting point for the next recce.
    func save() {
        let d = UserDefaults.standard
        d.set(camera.id, forKey: Prefs.defaultCamera)
        d.set(modeId, forKey: Prefs.defaultMode)
        d.set(lens.id, forKey: Prefs.defaultLens)
        d.set(focal, forKey: Prefs.defaultFocal)
        d.set(aspect, forKey: Prefs.defaultAspect)
    }

    /// The last choice on this phone, or Pocket 6K Pro + the generic prime set at 35mm + 2.39:1.
    static func last() -> RecceChoice {
        let d = UserDefaults.standard
        let camera = d.string(forKey: Prefs.defaultCamera).flatMap { Catalog.camera(id: $0) } ?? Catalog.defaultCamera
        let mode = camera.mode(id: d.string(forKey: Prefs.defaultMode)) ?? camera.sensorModes[0]
        let chosen = d.string(forKey: Prefs.defaultLens).flatMap { Catalog.lens(id: $0) }
        let lens = chosen ?? QuickRecce.lens(for: .prime, last: nil)
        let saved = d.double(forKey: Prefs.defaultFocal)
        let wanted = saved > 0 ? saved : (lens.isZoom ? 35 : lens.focalLengthMin)
        let focal = QuickRecce.nearestFocal(lens, wanted: wanted)
        let aspect = d.string(forKey: Prefs.defaultAspect) ?? "2.39:1"
        return RecceChoice(camera: camera, modeId: mode.id, lens: FocalOptions.lens(for: lens, focal: focal), focal: focal, aspect: aspect)
    }

    static func of(_ shot: RecceShot) -> RecceChoice {
        RecceChoice(camera: shot.baseCamera, modeId: shot.sensorMode.id, lens: shot.lens, focal: shot.focalMm, aspect: shot.aspectRatio)
    }
}

/// Setup sheet (Android's RecceSheet): 1 · camera (one tap for the Pocket family, "More…" for every camera),
/// 2 · lens kind (prime set, zoom, anamorphic; "Change" for a particular lens), 3 · frame; saved kits on top.
struct RecceSetupSheet: View {
    let title: String
    let subtitle: String
    let button: String
    let onDone: (RecceChoice) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var choice: RecceChoice
    /// The lens last used for each kind while the sheet is open, so switching kinds back and forth keeps choices.
    @State private var perKind: [QuickRecce.LensKind: LensProfile]
    @State private var kits: [RecceKitChoice] = KitStore.load()
    @State private var editKits = false
    @State private var savingKit = false
    @State private var kitName = ""

    init(title: String, subtitle: String, button: String, initial: RecceChoice, onDone: @escaping (RecceChoice) -> Void) {
        self.title = title; self.subtitle = subtitle; self.button = button; self.onDone = onDone
        _choice = State(initialValue: initial)
        _perKind = State(initialValue: [QuickRecce.LensKind.of(initial.lens): initial.lens])
    }

    private var mode: SensorMode { choice.camera.mode(id: choice.modeId) ?? choice.camera.sensorModes[0] }
    private var kind: QuickRecce.LensKind { QuickRecce.LensKind.of(choice.lens) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text(subtitle).font(.subheadline).foregroundStyle(Theme.label)
                    if !kits.isEmpty { kitSection }
                    cameraSection
                    lensSection
                    frameSection
                    Button("Save this camera + lens as a kit") {
                        kitName = "\(QuickRecce.shortName(choice.camera)) + \(QuickRecce.setName(choice.lens))"
                        savingKit = true
                    }
                    .font(.footnote).padding(.top, 14)
                    Button {
                        choice.save()
                        onDone(choice)
                        dismiss()
                    } label: {
                        Text(button).font(.system(size: 16, weight: .bold)).frame(maxWidth: .infinity).frame(height: 54)
                            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.white)
                    }
                    .buttonStyle(.plain).padding(.top, 10)
                }
                .padding(.horizontal, 18).padding(.bottom, 20)
            }
            .background(Color(red: 0.067, green: 0.067, blue: 0.078).ignoresSafeArea())
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.large)
            #endif
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .alert("Save kit", isPresented: $savingKit) {
                TextField("Name, e.g. A-cam", text: $kitName)
                Button("Save") {
                    KitStore.add(RecceKitChoice(name: kitName, cameraId: choice.camera.id, modeId: mode.id, lensId: choice.lens.id,
                                                focal: choice.focal, aspect: choice.aspect))
                    kits = KitStore.load()
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Camera, recording mode, lens, focal length and frame. Pick it later from this sheet.") }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 560)
        #endif
    }

    // MARK: sections

    private var kitSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                stepLabel("Saved kits")
                Spacer()
                Button(editKits ? "Done" : "Edit") { editKits.toggle() }.font(.footnote)
            }
            FlowLayout(spacing: 8) {
                ForEach(kits) { k in
                    let c = Catalog.camera(id: k.cameraId), l = Catalog.lens(id: k.lensId)
                    let active = c?.id == choice.camera.id && l?.id == choice.lens.id && abs(k.focal - choice.focal) < 0.5 && k.aspect == choice.aspect
                    SetupChip(text: editKits ? "✕ \(k.name)" : k.name, selected: active && !editKits) {
                        if editKits { KitStore.remove(k.name); kits = KitStore.load() }
                        else if let c, let l {
                            choice = RecceChoice(camera: c, modeId: c.mode(id: k.modeId)?.id ?? c.sensorModes[0].id, lens: l, focal: k.focal, aspect: k.aspect)
                            perKind[QuickRecce.LensKind.of(l)] = l
                        }
                    }
                }
            }
        }
    }

    private var cameraSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            stepLabel("1 · Camera")
            FlowLayout(spacing: 8) {
                let quick = QuickRecce.quickCameras.compactMap { Catalog.camera(id: $0.id) }
                let chips = quick.contains { $0.id == choice.camera.id } ? quick : [choice.camera] + quick
                ForEach(chips, id: \.id) { c in
                    SetupChip(text: QuickRecce.chipLabel(c), selected: c.id == choice.camera.id) { setCamera(c) }
                }
                NavigationLink {
                    LibraryView(mode: .pickCamera { c in setCamera(c) })
                } label: { SetupChipLabel(text: "More…", selected: false) }
                .buttonStyle(.plain)
            }
            if choice.camera.sensorModes.count > 1 {
                Menu {
                    ForEach(choice.camera.sensorModes) { m in
                        Button("\(m.name)  (\(m.sizeText))") { choice.modeId = m.id }
                    }
                } label: { Text("Recording: \(mode.name) ▾").font(.footnote) }
            }
        }
    }

    private var lensSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            stepLabel("2 · Lens")
            HStack(spacing: 8) {
                ForEach(QuickRecce.LensKind.allCases, id: \.self) { k in
                    SetupChip(text: k.label, selected: k == kind) {
                        if k != kind { chooseLens(QuickRecce.lens(for: k, last: perKind[k]), wanted: choice.focal) }
                    }
                }
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(QuickRecce.setName(choice.lens)).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(lensDetail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                NavigationLink {
                    LibraryView(mode: .pickLens { l in chooseLens(l, wanted: l.isZoom ? choice.focal : l.focalLengthMin) })
                } label: { Text("Change").font(.subheadline.weight(.semibold)) }
            }
            .padding(.top, 4)
        }
    }

    private var lensDetail: String {
        let focals = FocalOptions.focals(choice.lens)
        var parts: [String] = []
        if focals.count > 1, let a = focals.first, let b = focals.last {
            parts.append("\(String(format: "%g", a))–\(ShotPresets.focalText(b))")
        } else { parts.append(ShotPresets.focalText(choice.focal)) }
        if choice.lens.isAnamorphic { parts.append("\(String(format: "%g", choice.lens.anamorphicSqueeze))x squeeze") }
        let cov = Coverage.evaluate(lens: choice.lens, mode: mode)
        if cov != .unknown { parts.append(cov.label) }
        return parts.joined(separator: " · ")
    }

    private var frameSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            stepLabel("3 · Frame")
            FlowLayout(spacing: 8) {
                let frames = QuickRecce.frames.contains(choice.aspect) ? QuickRecce.frames : QuickRecce.frames + [choice.aspect]
                ForEach(frames, id: \.self) { a in
                    Button { choice.aspect = a } label: { FrameShapeChip(aspect: a, selected: a == choice.aspect) }
                        .buttonStyle(.plain)
                }
                Menu {
                    ForEach(ShotPresets.aspectRatios.filter { !QuickRecce.frames.contains($0) }, id: \.self) { a in
                        Button(a) { choice.aspect = a }
                    }
                } label: { SetupChipLabel(text: "More…", selected: false) }
            }
        }
    }

    /// "1 · Camera" → a red "01" and "CAMERA" in small capitals; other labels in small capitals.
    private func stepLabel(_ text: String) -> some View {
        let parts = text.components(separatedBy: " · ")
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            if parts.count == 2, let n = Int(parts[0]) {
                Text(String(format: "%02d", n)).font(Theme.number(12, .semibold)).foregroundStyle(Theme.accent)
                Text(parts[1].uppercased()).font(Theme.caps()).tracking(2).foregroundStyle(Theme.label)
            } else {
                Text(text.uppercased()).font(Theme.caps()).tracking(2).foregroundStyle(Theme.label)
            }
        }
        .padding(.top, 18)
    }

    // MARK: actions

    private func setCamera(_ c: CameraProfile) {
        guard c.id != choice.camera.id else { return }
        choice.camera = c
        choice.modeId = c.sensorModes[0].id
    }

    private func chooseLens(_ l: LensProfile, wanted: Double) {
        let f = QuickRecce.nearestFocal(l, wanted: wanted)
        choice.lens = FocalOptions.lens(for: l, focal: f)
        choice.focal = f
        perKind[QuickRecce.LensKind.of(l)] = choice.lens
    }
}

/// One selectable chip.
struct SetupChip: View {
    let text: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) { SetupChipLabel(text: text, selected: selected) }.buttonStyle(.plain)
    }
}

struct SetupChipLabel: View {
    let text: String
    let selected: Bool
    var body: some View {
        Text(text).font(.system(size: 13, weight: selected ? .bold : .medium))
            .padding(.horizontal, 14).frame(height: 36)
            .background(selected ? Theme.accent : Color.clear, in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(selected ? 0 : 0.14), lineWidth: 1))
            .foregroundStyle(selected ? Color.white : Color(white: 0.89))
            .contentShape(Capsule())
    }
}

/// A frame choice drawn as its shape, with its name under it.
struct FrameShapeChip: View {
    let aspect: String
    let selected: Bool
    var body: some View {
        let a = min(max(ShotPresets.aspectValue(aspect) ?? 1.78, 0.5), 3)
        let w: CGFloat = a >= 1.33 ? 34 : 24
        VStack(spacing: 5) {
            Rectangle().stroke(lineWidth: 1.5).frame(width: w, height: w / CGFloat(a))
            Text(aspect.replacingOccurrences(of: ":1", with: "")).font(Theme.number(11, selected ? .semibold : .medium))
        }
        .frame(width: 58, height: 54)
        .background(selected ? Theme.accent.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Theme.accent : Color.white.opacity(0.12), lineWidth: selected ? 1.5 : 1))
        .foregroundStyle(selected ? Theme.accentSoft : Color(white: 0.85))
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// Lays children out left to right, wrapping onto new rows.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        for row in rows {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row { var items: [Int] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        var y: CGFloat = 0
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            let needed = current.items.isEmpty ? size.width : current.width + spacing + size.width
            if !current.items.isEmpty && needed > width {
                rows.append(current)
                y += current.height + spacing
                current = Row(y: y)
            }
            current.width = current.items.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.items.append(i)
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}
