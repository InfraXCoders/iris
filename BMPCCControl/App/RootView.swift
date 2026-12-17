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
    @State private var shooting = false
    @ObservedObject private var link = CameraLink.shared

    var body: some View {
        let last = RecceChoice.last()
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        (Text("BMPCC ").foregroundColor(Theme.text) + Text("CTRL").foregroundColor(Theme.accent))
                            .font(.system(size: 20, weight: .semibold, design: .monospaced)).tracking(1)
                        Spacer()
                        Button { shooting = true } label: {
                            HStack(spacing: 8) {
                                Circle().fill(link.isConnected ? Color(red: 0.2, green: 0.78, blue: 0.35) : Color(white: 0.34)).frame(width: 7, height: 7)
                                Text(link.isConnected ? (link.cameraName ?? "Camera") : "No camera")
                                    .font(.system(size: 12, weight: .medium)).foregroundStyle(link.isConnected ? Theme.text : Theme.secondary).lineLimit(1)
                            }
                            .padding(.horizontal, 12).frame(height: 32)
                            .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    Text(Date.now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)).uppercased())
                        .font(Theme.caps()).tracking(2).foregroundStyle(Theme.label)
                        .padding(.top, 34)
                    Text("What are we\nshooting today?")
                        .font(.system(size: 30, weight: .semibold)).tracking(-0.5).foregroundStyle(Theme.text)
                        .padding(.top, 8)

                    Button { quickRecce() } label: { RecceHero(choice: last) }
                        .buttonStyle(.plain).padding(.top, 26)

                    HStack(spacing: 12) {
                        NavigationLink { SunPlannerView() } label: {
                            HomeTile(symbol: "sun.max", tint: Theme.sunGold, title: "Sun planner", detail: "Sun path, shadows, AR")
                        }
                        .buttonStyle(.plain)
                        Button { shooting = true } label: {
                            HomeTile(symbol: "video", tint: Theme.accent, title: "Shoot",
                                     detail: link.isConnected ? (link.cameraName ?? "Connected") : "Bluetooth camera control")
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 12)

                    HStack {
                        Text("RECENT").font(Theme.caps()).tracking(2).foregroundStyle(Theme.label)
                        Spacer()
                        NavigationLink { RecceListView() } label: { Text("All recces").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent) }
                    }
                    .padding(.top, 26)
                    if let recent = sessions.first {
                        NavigationLink { SessionDetailView(session: recent) } label: { RecentRow(session: recent) }
                            .buttonStyle(.plain).padding(.top, 10)
                    } else {
                        Text("No recces yet. Tap Recce to start one.").font(.footnote).foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(14).card().padding(.top, 10)
                    }

                    Text("LIBRARY").font(Theme.caps()).tracking(2).foregroundStyle(Theme.label).padding(.top, 22)
                    FlowLayout(spacing: 8) {
                        NavigationLink { RecceListView() } label: { ToolLink(text: "My recces · \(sessions.count)") }
                        NavigationLink { LibraryView(tab: .lenses) } label: { ToolLink(text: "Lenses") }
                        NavigationLink { LibraryView(tab: .cameras) } label: { ToolLink(text: "Cameras") }
                        NavigationLink { CoverageView() } label: { ToolLink(text: "Coverage") }
                        NavigationLink { RecceMapView() } label: { ToolLink(text: "Recce map") }
                        NavigationLink { PhoneInfoView() } label: { ToolLink(text: "Phone info") }
                        #if os(iOS)
                        NavigationLink { CalibrateView() } label: { ToolLink(text: CameraController.anyCalibration ? "Phone calibrated ✓" : "Calibrate phone") }
                        #endif
                    }
                    .buttonStyle(.plain).padding(.top, 10)

                    Text(versionText).font(Theme.number(10)).foregroundStyle(Color(white: 0.42))
                        .frame(maxWidth: .infinity).padding(.top, 28)
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
            }
            .background(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    Theme.background
                    RadialGradient(colors: [Theme.accent.opacity(0.16), .clear], center: .center, startRadius: 0, endRadius: 210)
                        .frame(width: 420, height: 320).offset(x: -80, y: -120)
                }
                .ignoresSafeArea()
            }
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
            .viewfinderCover(shot: $viewfinderShot)
            #if os(iOS)
            .fullScreenCover(isPresented: $shooting) { ShootEntryView() }
            #else
            .sheet(isPresented: $shooting) { ShootEntryView().frame(minWidth: 700, minHeight: 600) }
            #endif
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

/// The Recce card: a small picture of the frame lines for the last setup, and the way in.
struct RecceHero: View {
    let choice: RecceChoice

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Color(red: 0.165, green: 0.106, blue: 0.094), Color(red: 0.071, green: 0.063, blue: 0.078), Color(red: 0.043, green: 0.043, blue: 0.055)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            GeometryReader { g in
                let w = g.size.width - 44
                let h = min(w / max(ShotPresets.aspectValue(choice.aspect) ?? 1.78, 0.5), 96)
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(Color.black.opacity(0.55)).frame(width: w, height: 26).offset(x: 22, y: 14)
                    Rectangle().stroke(Color.white.opacity(0.85), lineWidth: 1.5).frame(width: w, height: h).offset(x: 22, y: 40)
                    Text("≈ \(ShotPresets.focalText(choice.focal)) · \(choice.aspect)").font(Theme.number(10)).foregroundStyle(.white.opacity(0.85))
                        .offset(x: 28, y: 46)
                }
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recce").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.text)
                    Text("Live frame lines · \(QuickRecce.shortName(choice.camera)) · \(QuickRecce.setName(choice.lens))")
                        .font(.system(size: 13)).foregroundStyle(Color(white: 0.73)).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.right").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44).background(Theme.accent, in: Circle())
            }
            .padding(20)
        }
        .frame(height: 210)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.hairline, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 22))
    }
}

/// A small tile on the home screen (Sun planner, Shoot).
struct HomeTile: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    var dashed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(tint)
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(dashed ? Color(white: 0.71) : Theme.text)
            Text(detail).font(Theme.number(11)).foregroundStyle(Theme.label).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
        .padding(16)
        .background(dashed ? Color(red: 0.059, green: 0.059, blue: 0.071) : Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(dashed ? 0.12 : 0.07), style: StrokeStyle(lineWidth: 1, dash: dashed ? [4, 4] : [])))
        .contentShape(RoundedRectangle(cornerRadius: 18))
    }
}

/// The last recce on the home screen.
struct RecentRow: View {
    let session: RecceSession
    var body: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 8)
                .fill(LinearGradient(colors: [Color(red: 0.23, green: 0.165, blue: 0.133), Color(red: 0.082, green: 0.082, blue: 0.1)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 64, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.projectName).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                Text("\(session.locationName) · \(session.shotCount) shot\(session.shotCount == 1 ? "" : "s")").font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(white: 0.43))
        }
        .padding(12)
        .card()
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct ToolLink: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(Color(white: 0.89))
            .padding(.horizontal, 14).frame(height: 34)
            .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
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
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("My recces")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { RecceMapView() } label: { Image(systemName: "map") }.accessibilityLabel("Map of recces")
            }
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
            .onChange(of: locator.location) { _, loc in
                guard let loc, location.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                Task {
                    if let name = await Places.name(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude),
                       location.trimmingCharacters(in: .whitespaces).isEmpty { location = name }
                }
            }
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
