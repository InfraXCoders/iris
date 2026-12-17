import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import RecceKit

/// Start screen (as on Android): Shoot mode, Recce mode (straight into the live viewfinder), Sun planner,
/// then the library and tools.
struct RootView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \RecceSession.modified, order: .reverse) private var sessions: [RecceSession]
    @State private var viewfinderShot: RecceShot?
    @State private var alert: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        (Text("BMPCC ").foregroundColor(.white) + Text("CTRL").foregroundColor(Theme.blue))
                            .font(.system(size: 26, weight: .bold, design: .monospaced))
                        Spacer()
                        Text("No camera").font(.footnote).foregroundStyle(Theme.muted)
                    }
                    Text("Choose how you want to work today.").font(.subheadline).foregroundStyle(.white.opacity(0.85))
                        .padding(.top, 30).padding(.bottom, 22)
                    ModeCard(symbol: "camera", title: "Shoot mode",
                             text: "Bluetooth control of your camera is coming in the next update.", highlighted: true)
                        .opacity(0.6)
                    Button { quickRecce() } label: {
                        ModeCard(symbol: "viewfinder", title: "Recce mode",
                                 text: "Live camera with your cinema camera's frame lines. Change camera, lens and frame on screen.")
                    }
                    .buttonStyle(.plain).padding(.top, 14)
                    if let recent = sessions.first {
                        let frames = recent.scenes.reduce(0) { $0 + $1.shots.reduce(0) { $0 + $1.references.count } }
                        NavigationLink { SessionDetailView(session: recent) } label: {
                            Text("Recent: Project “\(recent.projectName)” · \(frames) frame\(frames == 1 ? "" : "s")")
                                .font(.caption).foregroundStyle(.white.opacity(0.85)).frame(maxWidth: .infinity).padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                    } else { Spacer().frame(height: 14) }
                    NavigationLink { SunPlannerView() } label: {
                        ModeCard(symbol: "sun.max.fill", title: "Sun planner", text: "Where the sun and shadows fall at any time, on the live camera too.")
                    }
                    .buttonStyle(.plain)
                    Text("LIBRARY & TOOLS").font(.caption2.monospaced()).tracking(1.5).foregroundStyle(Theme.muted)
                        .padding(.top, 36).padding(.bottom, 10)
                    FlowLayout(spacing: 8) {
                        NavigationLink { RecceListView() } label: { ToolLink(text: "My recces · \(sessions.count)") }
                        NavigationLink { LibraryView(tab: .lenses) } label: { ToolLink(text: "Lenses · \(Catalog.lenses.count)") }
                        NavigationLink { LibraryView(tab: .cameras) } label: { ToolLink(text: "Cameras · \(Catalog.cameras.count)") }
                        NavigationLink { CoverageView() } label: { ToolLink(text: "Lens coverage") }
                    }
                    .buttonStyle(.plain)
                    Text(versionText).font(.caption2.monospaced()).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity).padding(.top, 28)
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
            }
            .background(Theme.navy.ignoresSafeArea())
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .viewfinderCover(shot: $viewfinderShot)
            .alert(alert ?? "", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "v\(v) · build \(b)"
    }

    /// Recce mode, Cadrage-style: straight into the live viewfinder with the last camera, recording mode, lens,
    /// focal length and frame. They're changed on the live picture (camera pill / Setup, focal chips, frame).
    private func quickRecce() {
        let c = RecceChoice.last()
        do {
            let shot = try RecceFactory.quickRecceShot(camera: c.camera, lens: c.lens, context: context)
            c.apply(to: shot)
            try context.save()
            viewfinderShot = shot
        } catch { alert = error.localizedDescription }
    }
}

/// A large mode card on the home screen.
struct ModeCard: View {
    let symbol: String
    let title: String
    let text: String
    var highlighted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: symbol).font(.system(size: 24)).foregroundStyle(Theme.blue).padding(.bottom, 6)
            Text(title).font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.ink)
            Text(text).font(.footnote).foregroundStyle(Theme.ink.opacity(0.85)).multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(highlighted ? Theme.blue : .clear, lineWidth: 2))
        .contentShape(Rectangle())
    }
}

struct ToolLink: View {
    let text: String
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .overlay(Capsule().stroke(Color(red: 0.23, green: 0.33, blue: 0.57), lineWidth: 1))
            .contentShape(Capsule())
    }
}

/// My recces: quick recce, search and filters, new project, import (Android's RecceListScreen).
struct RecceListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \RecceSession.modified, order: .reverse) private var sessions: [RecceSession]
    @State private var showNewSession = false
    @State private var viewfinderShot: RecceShot?
    @State private var importing = false
    @State private var alert: String?
    @State private var filters = RecceSearch.Filters()
    @State private var confirmDelete: RecceSession?

    private struct Hit: Identifiable {
        let session: RecceSession
        let matches: [String]
        var id: String { session.id }
    }

    private var hits: [Hit] {
        var byId: [String: RecceSession] = [:]
        for s in sessions { byId[s.id] = s }
        return RecceSearch.search(sessions.map { RecceExport.document(for: $0) }, filters)
            .compactMap { h in byId[h.session.id].map { Hit(session: $0, matches: h.matches) } }
    }

    var body: some View {
        List {
            Section {
                Button { quickRecce() } label: {
                    Label { VStack(alignment: .leading) {
                        Text("Quick recce").font(.headline)
                        Text("Open the live viewfinder with your last camera, lens and frame").font(.caption).foregroundStyle(.secondary)
                    } } icon: { Image(systemName: "viewfinder").foregroundStyle(Theme.accent) }
                }
            }
            if !sessions.isEmpty {
                Section { filterChips }
            }
            Section(filters.active ? "Found \(hits.count) of \(sessions.count)" : "My recces") {
                if sessions.isEmpty {
                    Text("No recces yet. Start a quick recce, tap + for a project, or import a JSON file from the Android app.")
                        .font(.callout).foregroundStyle(.secondary)
                } else if hits.isEmpty {
                    Text("Nothing matches. Try fewer words or clear the filters.").font(.callout).foregroundStyle(.secondary)
                }
                ForEach(hits) { hit in
                    NavigationLink { SessionDetailView(session: hit.session) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            SessionRow(session: hit.session)
                            if !hit.matches.isEmpty {
                                Text("Found in: " + hit.matches.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.accent)
                            }
                        }
                    }
                    .swipeActions { Button("Delete", role: .destructive) { confirmDelete = hit.session } }
                }
            }
            Section("More") {
                Button { importing = true } label: { Label("Import recce (JSON)", systemImage: "square.and.arrow.down") }
            }
        }
        .searchable(text: $filters.query, prompt: "Projects, places, scenes, shot and voice notes")
        .navigationTitle("My recces")
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button { showNewSession = true } label: { Image(systemName: "plus") } }
        }
        .sheet(isPresented: $showNewSession) { NewSessionSheet() }
        .viewfinderCover(shot: $viewfinderShot)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let s = try RecceExport.importFile(try result.get(), into: context)
                alert = "Imported “\(s.projectName)” with \(s.scenes.count) scene(s) and \(s.shotCount) shot(s)."
            } catch {
                alert = error.localizedDescription
            }
        }
        .alert(alert ?? "", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .confirmationDialog("Delete “\(confirmDelete?.projectName ?? "")”?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let s = confirmDelete { context.delete(s); try? context.save() }
                confirmDelete = nil
            }
        } message: { Text("Its scenes, shots, notes and reference photos are deleted from this device.") }
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                SetupChip(text: filters.time.label, selected: filters.time != .any) { filters.time = next(RecceSearch.When.allCases, filters.time) }
                SetupChip(text: filters.scene.label, selected: filters.scene != .any) { filters.scene = next(RecceSearch.SceneKind.allCases, filters.scene) }
                SetupChip(text: "With GPS", selected: filters.withLocation) { filters.withLocation.toggle() }
                SetupChip(text: "Sort: " + filters.sort.label, selected: false) { filters.sort = next(RecceSearch.Sort.allCases, filters.sort) }
                if filters.active {
                    SetupChip(text: "Clear", selected: false) { let sort = filters.sort; filters = RecceSearch.Filters(); filters.sort = sort }
                }
            }
        }
    }

    private func next<T: Equatable>(_ list: [T], _ v: T) -> T {
        let i = list.firstIndex(of: v) ?? 0
        return list[(i + 1) % list.count]
    }

    private func quickRecce() {
        let c = RecceChoice.last()
        do {
            let shot = try RecceFactory.quickRecceShot(camera: c.camera, lens: c.lens, context: context)
            c.apply(to: shot)
            try context.save()
            viewfinderShot = shot
        } catch { alert = error.localizedDescription }
    }
}

struct SessionRow: View {
    let session: RecceSession
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(session.projectName).font(.headline)
            Text(session.locationName).font(.subheadline).foregroundStyle(.secondary)
            Text("\(session.date.formatted(date: .abbreviated, time: .shortened)) · \(session.scenes.count) scene(s) · \(session.shotCount) shot(s)")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

struct NewSessionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @StateObject private var locator = LocationProvider()
    @State private var project = ""
    @State private var location = ""
    @State private var saveLocation = true

    var body: some View {
        NavigationStack {
            Form {
                TextField("Project name", text: $project)
                TextField("Location name", text: $location)
                Toggle("Save my current location (for sun times)", isOn: $saveLocation)
                if let e = locator.error { Text(e).font(.caption).foregroundStyle(.orange) }
            }
            .formStyle(.grouped)
            .navigationTitle("New recce")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Create") { create() } }
            }
            .onAppear { if saveLocation { locator.request() } }
            .onChange(of: saveLocation) { _, on in if on { locator.request() } }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 260)
        #endif
    }

    private func create() {
        let s = RecceFactory.newSession(project: project, location: location, in: context)
        if saveLocation, let loc = locator.location {
            s.latitude = loc.coordinate.latitude
            s.longitude = loc.coordinate.longitude
        }
        _ = RecceFactory.newScene(in: s, context: context)
        try? context.save()
        dismiss()
    }
}
