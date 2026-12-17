import XCTest
@testable import RecceKit

/// Same checks as Android's ReferenceCropTests.
final class ReferenceCropTests: XCTestCase {
    private let fx3 = Catalog.camera(id: "sony_fx3")!

    /// The shot's cinema frame: FX3 full-frame 4K, the generic prime at `mm`, frame `aspect`.
    private func frame(_ mm: Int, _ aspect: String) -> ReferenceFrame {
        Framing.reference(camera: fx3.using(modeId: "ff_4k"), lens: Catalog.lens(id: "generic_prime_\(mm)")!,
                          focalLengthMm: Double(mm), aspectRatio: ShotPresets.aspectValue(aspect))!
    }

    /// A phone whose camera sees 77° across the long side of a 4:3 picture, zoom 1...10.
    private struct Phone {
        let portrait: Bool
        var photoW: Int { portrait ? 3000 : 4000 }
        var photoH: Int { portrait ? 4000 : 3000 }
        var view: PreviewView { PreviewView.fromFormat(longSideFov: 77, longOverShort: 4.0 / 3, portrait: portrait) }
        var screenW: Double { portrait ? 1080 : 2340 }
        var screenH: Double { portrait ? 2340 : 1080 }
        var video: ScreenRect { Monitor.aspectFill(contentAspect: portrait ? 3.0 / 4 : 4.0 / 3, width: screenW, height: screenH) }
        var area: ScreenRect { Monitor.centredArea(width: screenW, height: screenH, side: 8, bar: portrait ? 500 : 8) }
    }

    /// What the viewfinder saves when a photo is taken, and tan(half angle) across the photo's width then.
    private func capture(_ mm: Int, _ aspect: String, _ phone: Phone, id: String = "x", time: Double = 0) -> (ReferenceCrop.Photo, Double) {
        let l = Monitor.layout(reference: frame(mm, aspect), view: phone.view, video: phone.video, area: phone.area, minZoom: 1, maxZoom: 10)
        let f = Monitor.frameInPicture(l.frame, video: l.picture ?? phone.video)
        let p = ReferenceCrop.Photo(id: id, date: Date(timeIntervalSince1970: time), frameX: f.x, frameY: f.y, frameWidth: f.width, frameHeight: f.height,
                                    cameraId: "sony_fx3", sensorModeId: "ff_4k", lensId: "generic_prime_\(mm)",
                                    focalLength: "\(mm)mm", aspectRatio: aspect)
        return (p, Optics.halfTan(phone.view.horizontalFov) / l.zoom)
    }

    func testUnchangedSettingsKeepTheSavedFrame() {
        for mm in [18, 35, 135] {
            for a in ["16:9", "1.85:1"] {
                let (p, _) = capture(mm, a, Phone(portrait: false))
                let c = ReferenceCrop.forShot(p, now: frame(mm, a))
                XCTAssertEqual(c.basis, .captured, "\(mm) \(a)")
                XCTAssertEqual(c.frame.width, p.frameWidth!, accuracy: 1e-12)
                XCTAssertEqual(c.frame.x, p.frameX!, accuracy: 1e-12)
                XCTAssertEqual(c.aspect(photoWidth: 4000, photoHeight: 3000), frame(mm, a).deliveredAspect, accuracy: 1e-6, "\(mm) \(a)")
            }
        }
    }

    func testCropFollowsLaterChanges() {
        for portrait in [false, true] {
            let phone = Phone(portrait: portrait)
            for from in [18, 35, 135] { for to in [18, 35, 135] { for a0 in ["16:9", "1.85:1"] { for a1 in ["16:9", "1.85:1"] {
                let (p, tanPhotoH) = capture(from, a0, phone)
                let now = frame(to, a1)
                let c = ReferenceCrop.forShot(p, now: now)
                let what = "\(from) \(a0) -> \(to) \(a1) \(portrait ? "portrait" : "landscape")"
                XCTAssertEqual(c.basis, from == to && a0 == a1 ? .captured : .recalculated, what)
                // Independent check: the crop covers exactly the new frame's angle of view on the photo...
                XCTAssertEqual(c.frame.width, now.tanHalfH / tanPhotoH, accuracy: 1e-9, what)
                // ...with the new frame's shape, centred where the frame was.
                XCTAssertEqual(c.aspect(photoWidth: phone.photoW, photoHeight: phone.photoH), now.deliveredAspect, accuracy: 1e-6, what)
                XCTAssertEqual(c.frame.midX, p.frameX! + p.frameWidth! / 2, accuracy: 1e-9, what)
                XCTAssertEqual(c.frame.midY, p.frameY! + p.frameHeight! / 2, accuracy: 1e-9, what)
            } } } }
        }
    }

    func testLensFocalLengthsScaleTheCrop() {
        let (p, _) = capture(35, "16:9", Phone(portrait: false))
        let c135 = ReferenceCrop.forShot(p, now: frame(135, "16:9"))
        let c18 = ReferenceCrop.forShot(p, now: frame(18, "16:9"))
        XCTAssertEqual(c135.frame.width / p.frameWidth!, 35.0 / 135, accuracy: 1e-9)
        XCTAssertEqual(c18.frame.width / p.frameWidth!, 35.0 / 18, accuracy: 1e-9)
        XCTAssertFalse(c135.needsPadding)
        // 18mm on a full-frame FX3 (89° wide) is wider than this phone sees (77°): dark padding, nothing invented.
        XCTAssertTrue(c18.needsPadding)
        let part = c18.photoPart!
        XCTAssertTrue(part.x >= 0 && part.y >= 0 && part.x + part.width <= 1 + 1e-9 && part.y + part.height <= 1 + 1e-9)
    }

    func testAspectRatioChangeKeepsWidth() {
        let (p, _) = capture(35, "16:9", Phone(portrait: false))
        let c = ReferenceCrop.forShot(p, now: frame(35, "1.85:1"))
        XCTAssertEqual(c.frame.width, p.frameWidth!, accuracy: 1e-9)
        XCTAssertLessThan(c.frame.height, p.frameHeight!)
        XCTAssertEqual(c.aspect(photoWidth: 4000, photoHeight: 3000), 1.85, accuracy: 1e-6)
    }

    func testMissingDataIsNeverInvented() {
        let old = ReferenceCrop.Photo(id: "a", date: Date(), frameX: 0.1, frameY: 0.2, frameWidth: 0.8, frameHeight: 0.45)
        let c = ReferenceCrop.forShot(old, now: frame(135, "16:9"))
        XCTAssertEqual(c.basis, .captured)
        XCTAssertEqual(c.frame.width, 0.8)
        var unknown = old
        unknown.cameraId = "sony_fx3"; unknown.lensId = "no_such_lens"; unknown.focalLength = "35mm"; unknown.aspectRatio = "16:9"
        XCTAssertNil(ReferenceCrop.captureReference(unknown))
        let none = ReferenceCrop.forShot(ReferenceCrop.Photo(id: "b", date: Date()), now: frame(35, "16:9"))
        XCTAssertEqual(none.basis, .noFrame)
        XCTAssertEqual(none.frame, ScreenRect(x: 0, y: 0, width: 1, height: 1))
        var nan = old; nan.frameWidth = .nan
        XCTAssertEqual(ReferenceCrop.forShot(nan, now: frame(35, "16:9")).basis, .noFrame)
        var zero = old; zero.frameHeight = 0
        XCTAssertEqual(ReferenceCrop.forShot(zero, now: frame(35, "16:9")).basis, .noFrame)
    }

    func testBestPhotoForTheShot() {
        let phone = Phone(portrait: false)
        let at18 = capture(18, "16:9", phone, id: "a", time: 1).0
        let at35 = capture(35, "16:9", phone, id: "b", time: 2).0
        let at135 = capture(135, "16:9", phone, id: "c", time: 3).0
        let all = [at18, at35, at135]
        XCTAssertEqual(ReferenceCrop.best(all, now: frame(35, "16:9"))?.id, "b")
        XCTAssertEqual(ReferenceCrop.best(all, now: frame(18, "16:9"))?.id, "a")
        let at35later = capture(35, "16:9", phone, id: "d", time: 4).0
        XCTAssertEqual(ReferenceCrop.best(all + [at35later], now: frame(35, "16:9"))?.id, "d")
        XCTAssertEqual(ReferenceCrop.best(all, now: frame(35, "1.85:1"))?.id, "c")
        let old1 = ReferenceCrop.Photo(id: "o1", date: Date(timeIntervalSince1970: 10), frameX: 0.1, frameY: 0.1, frameWidth: 0.8, frameHeight: 0.45)
        var old2 = old1; old2.id = "o2"; old2.date = Date(timeIntervalSince1970: 20)
        XCTAssertEqual(ReferenceCrop.best([old1, old2], now: frame(35, "16:9"))?.id, "o2")
        XCTAssertNil(ReferenceCrop.best([], now: frame(35, "16:9")))
    }

    func testPixelPlanInsideThePhoto() {
        let crop = ScreenRect(x: 0.1, y: 0.3, width: 0.8, height: 0.8 * 4000 / 3000 / 2.39 * 0.75)
        let p = ReferenceCrop.pixelPlan(crop, photoWidth: 4000, photoHeight: 3000, maxLongSide: 1600)
        XCTAssertEqual(p.outWidth, 1600)
        XCTAssertEqual(Double(p.outHeight), 1600.0 / (crop.width * 4000) * crop.height * 3000, accuracy: 1)
        XCTAssertEqual(p.src, ReferenceCrop.IntRect(left: 400, top: 900, right: 3600, bottom: Int(((0.3 + crop.height) * 3000).rounded())))
        XCTAssertEqual(p.dst, ReferenceCrop.IntRect(left: 0, top: 0, right: p.outWidth, bottom: p.outHeight))
        let small = ReferenceCrop.pixelPlan(ScreenRect(x: 0.45, y: 0.45, width: 0.1, height: 0.1), photoWidth: 4000, photoHeight: 3000, maxLongSide: 1600)
        XCTAssertEqual(small.outWidth, 400)
        XCTAssertEqual(small.outHeight, 300)
    }

    func testPixelPlanWiderThanThePhoto() {
        let p = ReferenceCrop.pixelPlan(ScreenRect(x: -0.25, y: -0.25, width: 1.5, height: 1.5), photoWidth: 4000, photoHeight: 3000, maxLongSide: 1200)
        XCTAssertEqual(p.outWidth, 1200)
        XCTAssertEqual(p.outHeight, 900)
        XCTAssertEqual(p.src, ReferenceCrop.IntRect(left: 0, top: 0, right: 4000, bottom: 3000))
        XCTAssertEqual(p.dst, ReferenceCrop.IntRect(left: 200, top: 150, right: 1000, bottom: 750))
        let off = ReferenceCrop.pixelPlan(ScreenRect(x: 1.2, y: 0, width: 0.5, height: 0.5), photoWidth: 4000, photoHeight: 3000)
        XCTAssertNil(off.src)
        XCTAssertNil(off.dst)
        XCTAssertNotNil(ReferenceCrop.pixelPlan(ScreenRect(x: 0.9, y: 0, width: 0.5, height: 0.5), photoWidth: 4000, photoHeight: 3000).src)
    }
}
