import SwiftUI
import CoreGraphics
import RecceKit
#if os(iOS)
import UIKit
private typealias PDFFont = UIFont
#else
import AppKit
private typealias PDFFont = NSFont
#endif

/// A4 shot list, Cadrage-style (same as the Android app): the recce's name, date and place, the camera / lens kits
/// (A, B…), then a card per shot: the reference photo cut to the shot's frame for its current settings (what the
/// selected camera, lens and aspect ratio would show; dark only where the phone couldn't see) on the left; number,
/// scene and shot, kit letter, focal length, settings and notes on the right. Cards are measured first and never split
/// across pages. Frame guides on the pictures are optional. Then the auto-sorted notes.
@MainActor
enum ReportPDF {
    static let pageSize = CGSize(width: 595, height: 842)   // A4 in points
    static let margin: CGFloat = 36
    /// Space for cards on a page: A4 minus the margins and the footer, with a little slack.
    static let pageSpace: CGFloat = 842 - 2 * 36 - 18

    // Shot cards: the picture fits inside imgW × imgH at its own shape, details to its right.
    static let imgW: CGFloat = 250
    static let imgH: CGFloat = 170
    static let noPhotoH: CGFloat = 56
    static let cardPad: CGFloat = 12
    static let textGap: CGFloat = 16
    static var textWidth: CGFloat { pageSize.width - 2 * margin - imgW - textGap }

    /// Pro cinema look on paper: near-black type, one deep red (#C62828).
    static let titleBlue = Color(red: 0.078, green: 0.078, blue: 0.086)
    static let red = Color(red: 0.776, green: 0.157, blue: 0.157)
    static let frameBlue = red
    static let kitColours: [Color] = [
        Color(red: 0.078, green: 0.078, blue: 0.086), red,
        Color(red: 0.18, green: 0.43, blue: 0.88), Color(red: 0.85, green: 0.55, blue: 0.05),
        Color(red: 0.45, green: 0.3, blue: 0.75),
    ]

    enum ReportError: LocalizedError {
        case cannotCreate
        var errorDescription: String? { "The PDF couldn't be created." }
    }

    /// A line of a card's text column.
    struct TextLine {
        let text: String
        let size: CGFloat
        let color: Color
        let maxLines: Int
    }

    /// One shot card, measured before drawing.
    struct Card: Identifiable {
        let id: String
        let scene: RecceScene
        let shot: RecceShot
        let kit: Int
        let number: String
        let title: String
        /// The picture (cut to the frame) and its size in the card; nil = no photo.
        let image: CGImage?
        let imageSize: CGSize?
        let missingText: String
        let lines: [TextLine]
        let titleHeight: CGFloat
        let height: CGFloat
    }

    struct Plan {
        let kits: [String]
        let cards: [Card]
        let pages: [[Int]]
        let headerHeight: CGFloat
        let hasPlace: Bool
        let hasNotes: Bool
        var pageCount: Int { pages.count + (hasNotes ? 1 : 0) }
    }

    /// Number of pages `make(for:)` produces.
    static func pageCount(for session: RecceSession) -> Int { plan(for: session, loadImages: false).pageCount }

    /// Makes the PDF. `frameGuides`: draw the frame edge and thirds on each picture. Reads and crops every photo.
    static func make(for session: RecceSession, frameGuides: Bool = false) throws -> URL {
        let url = FileStore.exportsFolder.appendingPathComponent(
            "\(FileStore.safeName(session.projectName))-\(FileStore.safeName(session.locationName))-Recce.pdf")
        try? FileManager.default.removeItem(at: url)

        var box = CGRect(origin: .zero, size: pageSize)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, [
            kCGPDFContextTitle as String: "\(session.projectName) – Shot list",
            kCGPDFContextCreator as String: "BMPCC Control",
        ] as CFDictionary) else { throw ReportError.cannotCreate }

        let plan = plan(for: session, loadImages: true)
        var pages: [AnyView] = plan.pages.enumerated().map { (i, idx) in
            AnyView(CardsPage(session: session, plan: plan, cards: idx.map { plan.cards[$0] }, first: i == 0, frameGuides: frameGuides))
        }
        if plan.hasNotes { pages.append(AnyView(NotesPage(session: session))) }

        let total = pages.count
        for (i, page) in pages.enumerated() {
            let view = PageFrame(title: session.projectName, page: i + 1, of: total) { page }
                .environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: view)
            renderer.proposedSize = ProposedViewSize(pageSize)
            renderer.render { _, draw in
                ctx.beginPDFPage(nil)
                draw(ctx)
                ctx.endPDFPage()
            }
        }
        ctx.closePDF()
        return url
    }

    // MARK: - Measuring

    static func kitKey(_ s: RecceShot) -> String {
        [s.cameraModel, s.sensorMode.name, s.aspectRatio, s.lens.series ?? s.lensModel].joined(separator: "  |  ")
    }

    static func plan(for s: RecceSession, loadImages: Bool) -> Plan {
        let rows = s.sortedScenes.flatMap { sc in sc.sortedShots.map { (sc, $0) } }
        var kits: [String] = []
        for (_, shot) in rows where !kits.contains(kitKey(shot)) { kits.append(kitKey(shot)) }
        let hasPlace = !s.locationName.trimmingCharacters(in: .whitespaces).isEmpty || s.latitude != nil
        let multiScene = s.scenes.count > 1
        let cards: [Card] = rows.map { (scene, shot) in
            let notes = s.sortedNotes.filter { $0.shotId == shot.id }
            let ref = shot.bestReference
            let size = ref.flatMap { ReferenceImages.photoSize($0.fileURL) }
            let crop = ref.map { shot.crop(of: $0) }
            var imageSize: CGSize?
            if let crop, let size {
                let f = ShotListLayout.fit(aspect: crop.aspect(photoWidth: Int(size.width), photoHeight: Int(size.height)),
                                           maxWidth: Double(imgW), maxHeight: Double(imgH))
                imageSize = CGSize(width: f.width, height: f.height)
            }
            var image: CGImage?
            if loadImages, let ref, imageSize != nil {
                image = ReferenceImages.cropped(ReferenceImages.request(ref, shot: shot, maxSide: 1200, lutId: nil))
            }
            let lines = textLines(shot, ref: ref, crop: crop, notes: notes)
            let number = multiScene ? "\(scene.sceneNumber).\(shot.shotNumber)" : shot.shotNumber
            let title = "\(shot.shotType.longName) · \(scene.heading)"
            let focal = shot.focalLength.isEmpty ? "—" : shot.focalLength
            let titleH = max(measure(number, size: 10, bold: true, width: 34, maxLines: 1),
                             measure(title, size: 10, width: textWidth - 34 - textWidthOf(focal, size: 10) - 26, maxLines: 2)) + 6
            let textH = titleH + lines.reduce(0) { $0 + measure($1.text, size: $1.size, width: textWidth, maxLines: $1.maxLines) + 3 }
            let pictureH = (imageSize != nil && (!loadImages || image != nil)) ? imageSize!.height : noPhotoH
            return Card(id: shot.id, scene: scene, shot: shot, kit: kits.firstIndex(of: kitKey(shot)) ?? 0, number: number, title: title,
                        image: image, imageSize: imageSize,
                        missingText: ref == nil ? "No reference photo" : "Reference photo not on this device",
                        lines: lines, titleHeight: titleH, height: cardPad + max(pictureH, textH) + cardPad)
        }
        let header = headerHeight(kits: kits.count, hasPlace: hasPlace)
        let pages = ShotListLayout.paginate(cards.map { Double($0.height) }, firstPage: Double(pageSpace - header), otherPages: Double(pageSpace))
        return Plan(kits: kits, cards: cards, pages: pages, headerHeight: header, hasPlace: hasPlace, hasNotes: !s.notes.isEmpty)
    }

    static func headerHeight(kits: Int, hasPlace: Bool) -> CGFloat { 30 + 16 + (hasPlace ? 14 : 0) + 8 + CGFloat(kits) * 15 + 13 + 12 }

    /// The card's text below the title: settings, extras, notes, where the picture comes from.
    static func textLines(_ shot: RecceShot, ref: ShotReference?, crop: ReferenceCrop.Result?, notes: [RecceNote]) -> [TextLine] {
        var out: [TextLine] = []
        func add(_ t: String, _ lines: Int, _ color: Color = Color(white: 0.27), _ size: CGFloat = 8) {
            if !t.trimmingCharacters(in: .whitespaces).isEmpty { out.append(TextLine(text: t, size: size, color: color, maxLines: lines)) }
        }
        add([shot.lensModel, shot.aspectRatio, shot.aperture, shot.movement.label].filter { !$0.isEmpty }.joined(separator: " · "), 2)
        add(["\(shot.fps)p", shot.shutter, "ISO \(shot.iso)", shot.nd == "None" || shot.nd.isEmpty ? nil : shot.nd, shot.whiteBalance]
            .compactMap { $0 }.joined(separator: " · "), 1, .gray)
        add([shot.lut.map { "LUT " + (LutLibrary.shared.name($0) ?? $0) },
             shot.plannedTime.map { "Planned " + SunText.clock($0) },
             shot.subjectPosition.isEmpty ? nil : "Subject: \(shot.subjectPosition)",
             shot.cameraPosition.isEmpty ? nil : "Camera: \(shot.cameraPosition)"].compactMap { $0 }.joined(separator: " · "), 2, .gray)
        add(([shot.notes] + notes.map(\.text)).filter { !$0.isEmpty }.joined(separator: "  ·  "), 4, .black)
        if let ref, let crop {
            add([ReferenceImages.basisText(ref, shot: shot, crop: crop), ref.calibrated == true ? "calibrated frame" : nil]
                .compactMap { $0 }.joined(separator: " · "), 2, .gray, 7.5)
        }
        let more = shot.references.count - 1
        if more > 0 { add("+ \(more) more reference photo\(more == 1 ? "" : "s") in the app", 1, .gray, 7.5) }
        return out
    }

    /// Height of `t` at `size` in `width`, at most `maxLines` lines.
    static func measure(_ t: String, size: CGFloat, bold: Bool = false, width: CGFloat, maxLines: Int) -> CGFloat {
        guard !t.trimmingCharacters(in: .whitespaces).isEmpty else { return 0 }
        let font = PDFFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        let r = (t as NSString).boundingRect(with: CGSize(width: max(width, 1), height: .greatestFiniteMagnitude),
                                             options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font], context: nil)
        let line = ceil(font.ascender - font.descender + font.leading)
        return ceil(min(r.height, line * CGFloat(maxLines))) + 2
    }

    static func textWidthOf(_ t: String, size: CGFloat) -> CGFloat {
        ceil((t as NSString).size(withAttributes: [.font: PDFFont.systemFont(ofSize: size)]).width)
    }
}

// MARK: - Page layout

private struct PageFrame<Content: View>: View {
    let title: String
    let page: Int
    let of: Int
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            Spacer(minLength: 0)
            HStack {
                Text("\(title) · Shot list · BMPCC Control")
                Spacer()
                Text("Page \(page) of \(of)")
            }
            .font(.system(size: 7)).foregroundStyle(.gray)
        }
        .padding(ReportPDF.margin)
        .frame(width: ReportPDF.pageSize.width, height: ReportPDF.pageSize.height, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(.black)
        .clipped()
    }
}

/// The kit letter in its colour.
private struct KitBadge: View {
    let kit: Int
    var body: some View {
        Text(String(Character(UnicodeScalar(UInt8(65 + kit % 26)))))
            .font(.system(size: 7.5, weight: .bold)).foregroundStyle(.white)
            .frame(width: 12, height: 12)
            .background(ReportPDF.kitColours[kit % ReportPDF.kitColours.count], in: RoundedRectangle(cornerRadius: 3))
    }
}

private struct CardsPage: View {
    let session: RecceSession
    let plan: ReportPDF.Plan
    let cards: [ReportPDF.Card]
    let first: Bool
    let frameGuides: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if first {
                Header(session: session, plan: plan, frameGuides: frameGuides).frame(height: plan.headerHeight, alignment: .topLeading)
                if plan.cards.isEmpty { Text("No shots yet.").font(.system(size: 10)).foregroundStyle(.gray) }
            }
            ForEach(cards) { c in
                CardView(card: c, frameGuides: frameGuides).frame(height: c.height, alignment: .topLeading).clipped()
            }
        }
    }
}

/// Title, date, place (with the day's sun times) and the kits, A, B…
private struct Header: View {
    let session: RecceSession
    let plan: ReportPDF.Plan
    let frameGuides: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(session.projectName).font(.system(size: 22, weight: .bold)).tracking(-0.4).foregroundStyle(ReportPDF.titleBlue).lineLimit(1)
                .frame(height: 30, alignment: .topLeading)
            Text(session.date.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 10)).foregroundStyle(.gray)
                .frame(height: 16, alignment: .topLeading)
            if plan.hasPlace {
                Text(placeLine).font(.system(size: 8.5)).foregroundStyle(.gray).lineLimit(1).frame(height: 14, alignment: .topLeading)
            }
            Spacer().frame(height: 8)
            ForEach(Array(plan.kits.enumerated()), id: \.offset) { i, k in
                HStack(spacing: 6) {
                    KitBadge(kit: i)
                    Text(k).font(.system(size: 9)).foregroundStyle(Color(white: 0.27)).lineLimit(1)
                }
                .frame(height: 15, alignment: .leading)
            }
            // Never more precise than it is: the phone's own lens data gives approximate frame lines.
            Text("Pictures: reference photos cut to each shot's frame (dark = outside the phone's view)"
                 + (frameGuides ? ", with frame guides" : "") + ". Approximate unless marked calibrated.")
                .font(.system(size: 7.5)).foregroundStyle(.gray).lineLimit(1).frame(height: 13, alignment: .topLeading)
        }
    }

    private var placeLine: String {
        var place = session.locationName
        if place.trimmingCharacters(in: .whitespaces).isEmpty, let lat = session.latitude, let lon = session.longitude {
            place = String(format: "%.5f, %.5f", lat, lon)
        }
        guard let lat = session.latitude, let lon = session.longitude else { return place }
        let day = Solar.day(for: session.date, latitude: lat, longitude: lon, timeZone: .current)
        return place + "  ·  Sunrise \(SunCard.time(day.sunrise))  ·  Sunset \(SunCard.time(day.sunset))  ·  Golden \(SunCard.range(day.goldenEvening))"
    }
}

/// One shot card: the picture on the left, its details on the right.
private struct CardView: View {
    let card: ReportPDF.Card
    let frameGuides: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: ReportPDF.textGap) {
                picture.frame(width: ReportPDF.imgW, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 0) {
                        Text(card.number).font(.system(size: 10, weight: .bold, design: .monospaced)).lineLimit(1).frame(width: 34, alignment: .leading)
                        Text(card.title).font(.system(size: 10)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                        KitBadge(kit: card.kit).padding(.horizontal, 6)
                        Text(card.shot.focalLength.isEmpty ? "—" : card.shot.focalLength).font(.system(size: 10, weight: .semibold, design: .monospaced)).lineLimit(1).fixedSize()
                    }
                    .frame(height: card.titleHeight, alignment: .topLeading)
                    ForEach(Array(card.lines.enumerated()), id: \.offset) { _, l in
                        Text(l.text).font(.system(size: l.size)).foregroundStyle(l.color).lineLimit(l.maxLines)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 3)
                    }
                }
                .frame(width: ReportPDF.textWidth, alignment: .topLeading)
            }
            .padding(.top, ReportPDF.cardPad)
        }
        // The rule between cards, drawn as a path at the card's top edge (a thin filled view can vanish when rendered).
        .overlay(alignment: .top) {
            Canvas { ctx, size in
                var p = Path()
                p.move(to: CGPoint(x: 0, y: 0.5)); p.addLine(to: CGPoint(x: size.width, y: 0.5))
                ctx.stroke(p, with: .color(Color(white: 0.78)), lineWidth: 0.7)
            }
            .frame(height: 1)
        }
    }

    /// The shot's reference photo cut to the frame at the frame's own shape; or, with no photo, a plain box saying so
    /// (nothing is made up).
    @ViewBuilder private var picture: some View {
        if let img = card.image, let size = card.imageSize {
            ZStack {
                Image(decorative: img, scale: 1).resizable()
                if frameGuides {
                    Canvas { ctx, s in
                        var p = Path()
                        for i in 1...2 {
                            let x = s.width * CGFloat(i) / 3, y = s.height * CGFloat(i) / 3
                            p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: s.height))
                            p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: s.width, y: y))
                        }
                        let c = CGPoint(x: s.width / 2, y: s.height / 2)
                        p.move(to: CGPoint(x: c.x - 6, y: c.y)); p.addLine(to: CGPoint(x: c.x + 6, y: c.y))
                        p.move(to: CGPoint(x: c.x, y: c.y - 6)); p.addLine(to: CGPoint(x: c.x, y: c.y + 6))
                        ctx.stroke(p, with: .color(.white.opacity(0.6)), lineWidth: 0.6)
                        ctx.stroke(Path(CGRect(origin: .zero, size: s)), with: .color(ReportPDF.frameBlue), lineWidth: 1.2)
                    }
                } else {
                    Rectangle().stroke(Color(white: 0.75), lineWidth: 0.5)
                }
            }
            .frame(width: size.width, height: size.height)
        } else {
            Rectangle().stroke(Color(white: 0.8), lineWidth: 0.8)
                .frame(width: ReportPDF.imgW, height: ReportPDF.noPhotoH)
                .overlay(Text(card.missingText).font(.system(size: 8.5)).foregroundStyle(.gray))
        }
    }
}

private struct NotesPage: View {
    let session: RecceSession

    var body: some View {
        let summary = NotesSorter.summarize(session.sortedNotes.map(\.text))
        VStack(alignment: .leading, spacing: 2) {
            Text("Recce notes, auto-sorted").font(.system(size: 16, weight: .bold))
            Text("Sorted by keywords (English, Hindi and Hinglish). Notes can appear in more than one group.")
                .font(.system(size: 9)).foregroundStyle(.gray)
            group("Composition", summary.composition)
            group("Lighting", summary.lighting)
            group("Movement", summary.movement)
            group("All notes", summary.general)
        }
    }

    @ViewBuilder private func group(_ title: String, _ items: [String]) -> some View {
        Text(title.uppercased()).font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.accent)
            .padding(.top, 10).padding(.bottom, 3)
        ForEach(Array(items.prefix(12).enumerated()), id: \.offset) { _, t in
            Text("• \(t)").font(.system(size: 9)).lineLimit(3)
        }
        if items.count > 12 { Text("+ \(items.count - 12) more").font(.system(size: 8)).foregroundStyle(.gray) }
    }
}
