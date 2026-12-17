import XCTest
@testable import RecceKit

/// Same checks as Android's MonitorTests.wideFramesShowThePictureInside.
final class WideFrameTests: XCTestCase {
    func testWideFramesShowThePictureInside() {
        let cam = Catalog.camera(id: "bmpcc_6k_pro")!
        let zoomLens = Catalog.lens(id: QuickRecce.genericZoomId)!
        for portrait in [true, false] {
            for aspect in [1.78, 2.39, 1.33] {
                for focal in [12.0, 14.0, 24.0, 50.0, 135.0] {
                    let (sw, sh) = portrait ? (1080.0, 2340.0) : (2340.0, 1080.0)
                    let video = Monitor.aspectFill(contentAspect: portrait ? 3.0 / 4 : 4.0 / 3, width: sw, height: sh)
                    let area = portrait ? Monitor.centredArea(width: sw, height: sh, side: 4, bar: 500)
                                        : Monitor.centredArea(width: sw, height: sh, side: 8, bar: 8)
                    // A phone whose widest lens sees 77 degrees across the long side, zoom 1...10.
                    let view = PreviewView.fromFormat(longSideFov: 77, longOverShort: 4.0 / 3, portrait: portrait)
                    let ref = Framing.reference(camera: cam, lens: zoomLens, focalLengthMm: focal, aspectRatio: aspect)!
                    let l = Monitor.layout(reference: ref, view: view, video: video, area: area, minZoom: 1, maxZoom: 10)
                    let what = "\(focal)mm \(aspect) \(portrait ? "portrait" : "landscape")"
                    // 1. The frame always fits the area, with its true shape.
                    XCTAssertLessThanOrEqual(l.frame.width, area.width + 1e-6, what)
                    XCTAssertLessThanOrEqual(l.frame.height, area.height + 1e-6, what)
                    XCTAssertEqual(l.frame.width / l.frame.height, ref.deliveredAspect, accuracy: 0.01, what)
                    if l.lines.fits {
                        XCTAssertNil(l.picture, what)
                        XCTAssertEqual(l.coverage.width, 1, what)
                    } else {
                        // 2. The picture is centred in the frame, at the widest zoom, its true size relative to the frame.
                        let p = l.picture!
                        XCTAssertEqual(l.zoom, 1, accuracy: 1e-9, what)
                        XCTAssertEqual(p.midX, l.frame.midX, accuracy: 1e-6, what)
                        XCTAssertEqual(p.midY, l.frame.midY, accuracy: 1e-6, what)
                        XCTAssertEqual(p.width / l.frame.width, Optics.halfTan(view.horizontalFov) / ref.tanHalfH, accuracy: 1e-6, what)
                        XCTAssertEqual(p.height / l.frame.height, Optics.halfTan(view.verticalFov) / ref.tanHalfV, accuracy: 1e-6, what)
                        XCTAssertEqual(p.width / p.height, portrait ? 0.75 : 4.0 / 3, accuracy: 1e-6, what)
                        XCTAssertTrue(l.coverage.width < 1 || l.coverage.height < 1 || p.width < video.width, what)
                        // 3. Saved with a photo, the frame keeps its true size around the photo; centred either way.
                        let f = Monitor.frameInPicture(l.frame, video: p)
                        if l.coverage.width < 1 || l.coverage.height < 1 { XCTAssertTrue(f.width > 1 + 1e-9 || f.height > 1 + 1e-9, what) }
                        let c = ReferenceCanvas.of(frameX: f.x, frameY: f.y, frameWidth: f.width, frameHeight: f.height)
                        XCTAssertEqual(c.photo.midX, 0.5, accuracy: 1e-6, what)
                        XCTAssertEqual(c.photo.midY, 0.5, accuracy: 1e-6, what)
                        XCTAssertEqual(c.frame!.midX, 0.5, accuracy: 1e-6, what)
                        XCTAssertEqual(c.frame!.midY, 0.5, accuracy: 1e-6, what)
                    }
                }
            }
        }
        // 12mm and 14mm on the Pocket 6K Pro are wider than this phone; 50 and 135 fit.
        let v = PreviewView.fromFormat(longSideFov: 77, longOverShort: 4.0 / 3, portrait: false)
        let video = Monitor.aspectFill(contentAspect: 4.0 / 3, width: 2340, height: 1080)
        let area = Monitor.centredArea(width: 2340, height: 1080, side: 8, bar: 8)
        func picture(_ f: Double, _ a: Double) -> ScreenRect? {
            Monitor.layout(reference: Framing.reference(camera: cam, lens: zoomLens, focalLengthMm: f, aspectRatio: a)!,
                           view: v, video: video, area: area, minZoom: 1, maxZoom: 10).picture
        }
        XCTAssertNotNil(picture(12, 2.39))
        XCTAssertNotNil(picture(14, 1.78))
        XCTAssertNil(picture(50, 2.39))
        XCTAssertNil(picture(135, 2.39))
        // A normal frame inside the photo stays as it was.
        let inside = ReferenceCanvas.of(frameX: 0.1, frameY: 0.2, frameWidth: 0.8, frameHeight: 0.5)
        XCTAssertEqual(inside.widthInPhotos, 1, accuracy: 1e-9)
        XCTAssertEqual(inside.frame!.x, 0.1, accuracy: 1e-9)
        XCTAssertNil(ReferenceCanvas.of(frameX: nil, frameY: nil, frameWidth: nil, frameHeight: nil).frame)
        // A frame saved inside the picture is clamped to it; a wider one keeps its true size.
        let pic = ScreenRect(x: 0, y: 0, width: 100, height: 100)
        XCTAssertEqual(Monitor.frameInPicture(ScreenRect(x: 10, y: 20, width: 80, height: 50), video: pic), ScreenRect(x: 0.1, y: 0.2, width: 0.8, height: 0.5))
        XCTAssertEqual(Monitor.frameInPicture(ScreenRect(x: -20, y: 10, width: 140, height: 80), video: pic), ScreenRect(x: -0.2, y: 0.1, width: 1.4, height: 0.8))
    }
}
