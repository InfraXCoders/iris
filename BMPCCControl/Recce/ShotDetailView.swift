import SwiftUI
import SwiftData
import RecceKit

struct ShotDetailView: View {
    @Bindable var shot: RecceShot
    @Environment(\.modelContext) private var context
    @State private var viewfinderShot: RecceShot?
    @State private var showNote = false

    var body: some View {
        Form {
            Section {
                Button { viewfinderShot = shot } label: {
                    Label("Open director's viewfinder", systemImage: "viewfinder").font(.headline)
                }
            }

            Section("Shot") {
                TextField("Shot number", text: $shot.shotNumber)
                Picker("Shot type", selection: $shot.shotType) {
                    ForEach(ShotType.allCases) { Text("\($0.label) – \($0.longName)").tag($0) }
                }
                Picker("Camera movement", selection: $shot.movement) {
                    ForEach(CameraMovement.allCases) { Text($0.label).tag($0) }
                }
                TextField("Subject movement", text: $shot.subjectMovement)
                TextField("Camera position", text: $shot.cameraPosition)
                TextField("Subject position", text: $shot.subjectPosition)
                PresetPicker(title: "Camera height", value: $shot.cameraHeight, options: ShotPresets.cameraHeights)
                LabeledContent("Distance to subject (m)") {
                    TextField("m", value: $shot.estimatedDistance, format: .number)
                        .multilineTextAlignment(.trailing)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                }
            }

            Section("Camera & lens") {
                NavigationLink { LibraryView(mode: .pickCamera { c in shot.apply(camera: c) }) } label: {
                    LabeledContent("Camera", value: shot.cameraModel)
                }
                if shot.baseCamera.sensorModes.count > 1 {
                    Picker("Recording mode", selection: Binding(get: { shot.sensorMode.id },
                                                                set: { shot.sensorModeId = $0; shot.touch() })) {
                        ForEach(shot.baseCamera.sensorModes) { Text($0.name).tag($0.id) }
                    }
                }
                NavigationLink { LibraryView(mode: .pickLens { l in shot.apply(lens: l) }) } label: {
                    LabeledContent("Lens", value: shot.lensModel)
                }
                FocalControl(shot: shot)
                TextField("Aperture / T-stop", text: $shot.aperture)
                PresetPicker(title: "Aspect ratio", value: $shot.aspectRatio, options: ShotPresets.aspectRatios)
            }

            Section("Exposure") {
                PresetPicker(title: "Frame rate", value: $shot.fps, options: ShotPresets.frameRates)
                PresetPicker(title: "Shutter", value: $shot.shutter, options: ShotPresets.shutterAngles)
                PresetPicker(title: "ISO", value: $shot.iso, options: ShotPresets.isos)
                PresetPicker(title: "ND", value: $shot.nd, options: ShotPresets.ndFilters)
                PresetPicker(title: "White balance", value: $shot.whiteBalance, options: ShotPresets.whiteBalances)
            }

            FramingSection(shot: shot)

            Section("Sun") {
                NavigationLink { SunPlannerView(session: shot.scene?.session, shot: shot) } label: {
                    LabeledContent {
                        Text(shot.plannedTime.map { "\($0.formatted(date: .abbreviated, time: .omitted)), \(SunText.clock($0))" } ?? "Not planned")
                    } label: { Label("Sun planner", systemImage: "sun.max.fill") }
                }
            }

            Section("Reference photos") {
                let refs = shot.references.sorted { $0.date < $1.date }
                if refs.isEmpty {
                    Text("Capture frames from the viewfinder; they're saved here with the frame lines.").foregroundStyle(.secondary)
                }
                ForEach(refs) { ref in ReferencePhoto(reference: ref, shot: shot) }
                    .onDelete { idx in
                        for i in idx {
                            try? FileManager.default.removeItem(at: refs[i].fileURL)
                            context.delete(refs[i])
                        }
                        try? context.save()
                    }
            }

            if !shot.markers.isEmpty {
                Section("Markers") {
                    ForEach(shot.markers) { m in
                        Label("\(m.markerType.label)  (\(Int(m.x * 100))%, \(Int(m.y * 100))%)", systemImage: m.markerType.symbol)
                    }
                    .onDelete { idx in
                        let list = shot.markers
                        for i in idx { context.delete(list[i]) }
                        try? context.save()
                    }
                }
            }

            Section("Notes") {
                TextField("Shot notes", text: $shot.notes, axis: .vertical).lineLimit(2...8)
                if let session = shot.scene?.session {
                    ForEach(session.sortedNotes.filter { $0.shotId == shot.id }) { NoteRow(note: $0) }
                    Button { showNote = true } label: { Label("Add voice or text note", systemImage: "mic.fill") }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Shot \(shot.shotNumber)")
        .viewfinderCover(shot: $viewfinderShot)
        .sheet(isPresented: $showNote) {
            if let session = shot.scene?.session { NoteComposer(session: session, shotId: shot.id) }
        }
        .onDisappear { shot.touch(); try? context.save() }
    }
}

/// A picker of common values that also keeps a custom value (e.g. one imported from Android).
struct PresetPicker: View {
    let title: String
    @Binding var value: String
    let options: [String]

    var body: some View {
        let all = options.contains(value) || value.isEmpty ? options : [value] + options
        Picker(title, selection: $value) {
            ForEach(all, id: \.self) { Text($0).tag($0) }
        }
    }
}

/// Focal length: a slider for zooms, fixed for primes, plus quick buttons.
struct FocalControl: View {
    @Bindable var shot: RecceShot

    var body: some View {
        let lens = shot.lens
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Focal length", value: shot.focalLength)
            if lens.isZoom {
                Slider(value: Binding(get: { shot.focalMm },
                                      set: { shot.focalLength = ShotPresets.focalText($0.rounded()); shot.touch() }),
                       in: lens.focalLengthMin...lens.focalLengthMax, step: 1)
            }
            if lens.quickFocalLengths.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(lens.quickFocalLengths, id: \.self) { f in
                            Button(ShotPresets.focalText(f)) { shot.focalLength = ShotPresets.focalText(f); shot.touch() }
                                .buttonStyle(.bordered)
                                .tint(abs(shot.focalMm - f) < 0.5 ? Theme.accent : .gray)
                        }
                    }
                }
            }
        }
    }
}

/// Calculated framing for the shot (RecceKit).
struct FramingSection: View {
    let shot: RecceShot

    var body: some View {
        Section {
            if let ref = shot.reference {
                LabeledContent("Horizontal view", value: ref.deliveredFov.horizontal.degreesText)
                LabeledContent("Vertical view", value: ref.deliveredFov.vertical.degreesText)
                LabeledContent("Diagonal view", value: ref.deliveredFov.diagonal.degreesText)
                LabeledContent("Full-frame equivalent",
                               value: "\(Int(Optics.equivalentFocalLength(shot.focalMm, sensorWidthMm: shot.camera.sensorWidthMm).rounded()))mm")
                LabeledContent("Crop factor", value: String(format: "%.2fx", ref.cropFactor))
                if shot.lens.isAnamorphic {
                    LabeledContent("Anamorphic", value: String(format: "%.1fx squeeze, desqueezed %.2f:1", shot.lens.anamorphicSqueeze,
                                                                ref.captureWidthMm / ref.captureHeightMm))
                }
                let coverage = Coverage.evaluate(lens: shot.lens, mode: shot.sensorMode)
                NavigationLink { CoverageView(cameraId: shot.baseCamera.id, lensId: shot.lens.id, modeId: shot.sensorMode.id) } label: {
                    LabeledContent("Lens coverage") {
                        HStack(spacing: 6) {
                            Text(coverage.label)
                            CoverageBadge(coverage: coverage, nominal: Coverage.circle(for: shot.lens)?.nominal ?? false)
                        }
                    }
                }
                if !Coverage.sharesMount(camera: shot.baseCamera, lens: shot.lens) {
                    LabeledContent("Mount", value: "Adapter needed")
                }
                if shot.lens.minimumFocusDistance > 0 {
                    LabeledContent("Minimum focus", value: String(format: "%.2f m", shot.lens.minimumFocusDistance))
                }
            } else {
                Text("Check the focal length and aspect ratio.").foregroundStyle(.secondary)
            }
        } header: { Text("Framing") } footer: {
            Text("Calculated from the \(shot.camera.model)'s sensor (\(String(format: "%.2f × %.2f mm", shot.camera.sensorWidthMm, shot.camera.sensorHeightMm))) with rectilinear lens geometry.")
        }
    }
}

/// A reference photo: cut to the shot's frame for its current settings ("Frame"), or the whole photo with the frame
/// drawn on it ("Full photo"); neutral or through the shot's LUT. Under it: when it was taken, the settings then, how
/// exact the frame is and where the crop comes from.
struct ReferencePhoto: View {
    let reference: ShotReference
    let shot: RecceShot
    @State private var showCrop = true
    @State private var graded = true
    @State private var full: CGImage?

    var body: some View {
        let crop = shot.crop(of: reference)
        let lutId = graded ? shot.lut : nil
        VStack(alignment: .leading, spacing: 6) {
            if let size = ReferenceImages.photoSize(reference.fileURL) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        SetupChip(text: "Frame", selected: showCrop) { showCrop = true }
                        SetupChip(text: "Full photo", selected: !showCrop) { showCrop = false }
                        if let id = shot.lut {
                            SetupChip(text: "Neutral", selected: !graded) { graded = false }.padding(.leading, 8)
                            SetupChip(text: LutLibrary.shared.name(id) ?? "Graded", selected: graded) { graded = true }
                        }
                    }
                }
                if showCrop {
                    let aspect = min(max(crop.aspect(photoWidth: Int(size.width), photoHeight: Int(size.height)), 0.2), 6)
                    CroppedReferenceImage(request: ReferenceImages.request(reference, shot: shot, maxSide: 1600, lutId: lutId),
                                          aspect: CGFloat(aspect))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    PhotoInFrame(image: full.map { Image(decorative: $0, scale: 1) }, pixelSize: size,
                                 frame: crop.basis == .noFrame ? nil : crop.frame, lineWidth: 2)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .task(id: "\(reference.fileName)|\(lutId ?? "-")") {
                            let url = reference.fileURL, input = LutFiles.input(lutId)
                            full = await Task.detached(priority: .userInitiated) {
                                ReferenceImages.full(url, maxSide: 2000, lutId: lutId, input: input)
                            }.value
                        }
                }
            } else {
                Label("Photo not on this device (\(reference.fileName))", systemImage: "photo.badge.exclamationmark")
                    .foregroundStyle(.secondary)
            }
            Text(caption(crop)).font(.caption).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
    }

    private func caption(_ crop: ReferenceCrop.Result) -> String {
        let settings = [reference.cameraId.flatMap { Catalog.camera(id: $0)?.model }, reference.focalLength, reference.aspectRatio]
            .compactMap { $0 }.joined(separator: " · ")
        let exact: String? = reference.calibrated.map { $0 ? "calibrated frame" : "approximate frame" }
        return [reference.date.formatted(date: .abbreviated, time: .shortened), settings.isEmpty ? nil : settings, exact,
                ReferenceImages.basisText(reference, shot: shot, crop: crop)]
            .compactMap { $0 }.joined(separator: "\n")
    }
}

/// A reference photo with its saved frame (PDF). See `PhotoInFrame`.
struct FramedPhoto: View {
    let image: PlatformImage
    let reference: ShotReference
    var lineWidth: CGFloat = 1.5

    var body: some View {
        let frame = (reference.frameX != nil) ? ReferenceCrop.savedFrame(reference.cropPhoto) : nil
        PhotoInFrame(image: Image(platformImage: image), pixelSize: image.size, frame: frame, lineWidth: lineWidth)
    }
}

/// A photo with a frame drawn on it. The canvas covers both the photo and the frame, so a frame wider than the
/// phone could see shows the photo inside it with the part the phone couldn't see drawn dark (Android's ReferenceCanvas).
struct PhotoInFrame: View {
    /// nil while loading.
    let image: Image?
    let pixelSize: CGSize
    /// Fractions of the photo (may extend past 0...1); nil = no frame.
    let frame: ScreenRect?
    var lineWidth: CGFloat = 1.5

    var body: some View {
        let c = ReferenceCanvas.of(frameX: frame?.x, frameY: frame?.y, frameWidth: frame?.width, frameHeight: frame?.height)
        let aspect: CGFloat = pixelSize.height > 0
            ? (pixelSize.width * CGFloat(c.widthInPhotos)) / (pixelSize.height * CGFloat(c.heightInPhotos)) : 1
        ReferenceImages.padding
            .aspectRatio(aspect, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    let W = geo.size.width, H = geo.size.height
                    if let image {
                        image.resizable()
                            .frame(width: W * CGFloat(c.photo.width), height: H * CGFloat(c.photo.height))
                            .position(x: W * CGFloat(c.photo.midX), y: H * CGFloat(c.photo.midY))
                    }
                    if let f = c.frame {
                        Rectangle().stroke(Theme.frameLine, lineWidth: lineWidth)
                            .frame(width: W * CGFloat(f.width), height: H * CGFloat(f.height))
                            .position(x: W * CGFloat(f.midX), y: H * CGFloat(f.midY))
                    }
                }
            }
    }
}
