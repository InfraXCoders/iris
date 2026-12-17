import SwiftUI
import RecceKit

/// Every saved frame of a scene side by side, cut to its frame lines for the shot's current settings, to compare
/// framing options (Android's CompareScreen).
struct CompareView: View {
    let scene: RecceScene
    @State private var columns = 2
    @State private var graded = true

    private struct Frame: Identifiable {
        let shot: RecceShot
        let ref: ShotReference
        var id: String { "\(shot.id)/\(ref.id)" }
    }

    private var frames: [Frame] {
        scene.sortedShots.flatMap { shot in shot.references.sorted { $0.date < $1.date }.map { Frame(shot: shot, ref: $0) } }
    }

    var body: some View {
        let list = frames
        ScrollView {
            if list.isEmpty {
                Text("No saved frames in this scene yet. In the viewfinder, the white button saves a frame to the shot.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(24)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 12) {
                    ForEach(list) { f in
                        NavigationLink { ShotDetailView(shot: f.shot) } label: { card(f) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(10)
            }
        }
        .navigationTitle("Compare · Scene \(scene.sceneNumber)")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if list.contains(where: { $0.shot.lut != nil }) {
                    Button(graded ? "Neutral" : "Graded") { graded.toggle() }
                }
                Button(columns == 2 ? "1 column" : "2 columns") { columns = columns == 2 ? 1 : 2 }
            }
        }
    }

    private func card(_ f: Frame) -> some View {
        let lutId = graded ? f.shot.lut : nil
        let crop = f.shot.crop(of: f.ref)
        let size = ReferenceImages.photoSize(f.ref.fileURL)
        return VStack(alignment: .leading, spacing: 2) {
            if let size {
                CroppedReferenceImage(request: ReferenceImages.request(f.ref, shot: f.shot, maxSide: 1200, lutId: lutId),
                                      aspect: CGFloat(min(max(crop.aspect(photoWidth: Int(size.width), photoHeight: Int(size.height)), 0.2), 6)))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                RoundedRectangle(cornerRadius: 6).fill(Color(red: 0.13, green: 0.25, blue: 0.5)).aspectRatio(16.0 / 9, contentMode: .fit)
                    .overlay(Text("Photo not on this device").font(.caption2).foregroundStyle(.white.opacity(0.7)))
            }
            Text("Shot \(f.shot.shotNumber) · \(f.shot.shotType.label)").font(.subheadline.weight(.semibold))
            Text("\(f.shot.focalLength) · \(f.shot.aspectRatio) · \(f.shot.lens.series ?? f.shot.lens.model)"
                 + (lutId.flatMap { LutLibrary.shared.name($0) }.map { " · " + $0 } ?? ""))
                .font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
