import SwiftUI
import SwiftData
import RecceKit

struct SessionDetailView: View {
    @Bindable var session: RecceSession
    @Environment(\.modelContext) private var context
    @StateObject private var locator = LocationProvider()
    @State private var showNote = false
    @State private var exportURL: URL?
    @State private var exportError: String?
    @State private var exporting = false

    var body: some View {
        Form {
            Section("Recce") {
                TextField("Project", text: $session.projectName)
                TextField("Location", text: $session.locationName)
                DatePicker("Date", selection: $session.date)
                HStack {
                    if let lat = session.latitude, let lon = session.longitude {
                        Text(String(format: "%.5f, %.5f", lat, lon)).font(Theme.mono).foregroundStyle(.secondary)
                    } else {
                        Text("No location saved").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(locator.isLocating ? "Locating…" : "Use my location") { locator.request() }
                        .disabled(locator.isLocating)
                }
                if let e = locator.error { Text(e).font(.caption).foregroundStyle(.orange) }
                if session.hasLocation {
                    NavigationLink { RecceMapView(focusSessionId: session.id) } label: { Label("Show on map", systemImage: "map") }
                }
            }

            Section("Sun") {
                NavigationLink { SunPlannerView(session: session) } label: {
                    Label { VStack(alignment: .leading) {
                        Text("Sun planner")
                        Text("Time slider, sun path, sun in the camera (AR), when the sun reaches a spot").font(.caption).foregroundStyle(.secondary)
                    } } icon: { Image(systemName: "sun.max.fill").foregroundStyle(SunText.gold) }
                }
                if let lat = session.latitude, let lon = session.longitude {
                    SunCard(latitude: lat, longitude: lon, date: session.date,
                            skyline: session.skyline.isEmpty ? nil : Skyline(session.skyline))
                } else {
                    Text("Save a location to see sunrise, sunset, golden hour and blue hour.").foregroundStyle(.secondary)
                }
            }

            Section("Scenes") {
                ForEach(session.sortedScenes) { scene in
                    NavigationLink { SceneDetailView(scene: scene) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Scene \(scene.sceneNumber)").font(.headline)
                            Text(scene.heading).font(.caption).foregroundStyle(.secondary)
                            Text("\(scene.shots.count) shot(s) · \(scene.lighting.label)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { idx in
                    let list = session.sortedScenes
                    for i in idx { context.delete(list[i]) }
                    session.touch()
                    try? context.save()
                }
                Button { _ = RecceFactory.newScene(in: session, context: context); try? context.save() } label: {
                    Label("Add scene", systemImage: "plus")
                }
            }

            Section {
                ForEach(session.sortedNotes) { note in NoteRow(note: note) }
                    .onDelete { idx in
                        let list = session.sortedNotes
                        for i in idx { context.delete(list[i]) }
                        try? context.save()
                    }
                Button { showNote = true } label: { Label("Add voice or text note", systemImage: "mic.fill") }
            } header: { Text("Notes") } footer: {
                Text("Notes are auto-sorted into composition, lighting and movement for the report (English, Hindi and Hinglish).")
            }

            Section("Director / DoP notes") {
                TextField("Look, references, intentions…", text: $session.directorDopNotes, axis: .vertical).lineLimit(3...8)
            }
            Section("Location notes") {
                TextField("Power, parking, permissions, noise…", text: $session.generalLocationNotes, axis: .vertical).lineLimit(3...8)
            }

            Section("Share") {
                Button { makePDF(frameGuides: false) } label: {
                    Label { VStack(alignment: .leading) {
                        Text(exporting ? "Creating PDF…" : "Create PDF shot list")
                        Text("Cadrage-style: each shot's photo cut to its frame, settings and notes").font(.caption).foregroundStyle(.secondary)
                    } } icon: { Image(systemName: "doc.richtext") }
                }
                .disabled(exporting)
                Button { makePDF(frameGuides: true) } label: {
                    Label { VStack(alignment: .leading) {
                        Text("PDF with frame guides")
                        Text("The same, with the frame edge, thirds and centre on each picture").font(.caption).foregroundStyle(.secondary)
                    } } icon: { Image(systemName: "squareshape.split.3x3") }
                }
                .disabled(exporting)
                Button { makeJSON() } label: { Label("Export JSON (works with the Android app)", systemImage: "curlybraces") }
                if let url = exportURL {
                    ShareLink(item: url) { Label("Share \(url.lastPathComponent)", systemImage: "square.and.arrow.up") }
                }
                if let e = exportError { Text(e).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(session.projectName)
        .sheet(isPresented: $showNote) { NoteComposer(session: session, shotId: nil) }
        .onChange(of: locator.location) { _, loc in
            guard let loc else { return }
            session.latitude = loc.coordinate.latitude
            session.longitude = loc.coordinate.longitude
            session.touch()
            // A place name for an empty or default location.
            let current = session.locationName.trimmingCharacters(in: .whitespaces)
            if current.isEmpty || current == "Location" || current == "Location scouting" {
                Task {
                    if let name = await Places.name(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude) {
                        session.locationName = name
                        session.touch()
                    }
                }
            }
        }
        .onDisappear { session.touch(); try? context.save() }
    }

    private func makePDF(frameGuides: Bool) {
        exporting = true
        exportError = nil
        exportURL = nil
        Task { @MainActor in
            // Let "Creating PDF…" show before the photos are read and cropped.
            try? await Task.sleep(nanoseconds: 50_000_000)
            do { exportURL = try ReportPDF.make(for: session, frameGuides: frameGuides) } catch { exportError = error.localizedDescription }
            exporting = false
        }
    }

    private func makeJSON() {
        exportError = nil
        do { exportURL = try RecceExport.jsonFile(for: session) } catch { exportError = error.localizedDescription }
    }
}

struct NoteRow: View {
    let note: RecceNote
    var body: some View {
        let s = note.sorted
        VStack(alignment: .leading, spacing: 4) {
            Text(note.text)
            HStack(spacing: 6) {
                Text(note.date.formatted(date: .omitted, time: .shortened))
                Text(note.language)
                if s.composition != nil { Tag(text: "Composition") }
                if s.lighting != nil { Tag(text: "Lighting") }
                if NotesSorter.isMovement(note.text) { Tag(text: "Movement") }
                if let f = s.focalLength { Tag(text: f) }
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct Tag: View {
    let text: String
    var body: some View {
        Text(text).padding(.horizontal, 6).padding(.vertical, 2)
            .background(Theme.accent.opacity(0.25), in: Capsule())
    }
}
