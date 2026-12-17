import Foundation

/// Where the cinema frame falls in a reference photo, for the shot's *current* settings, and how to cut it out
/// (same as Android's ReferenceCrop).
///
/// The photo stores where the frame was when it was taken (fractions of the photo; a frame wider than the phone
/// could see extends past 0...1). For a rectilinear lens, the frame's size on the photo is proportional to
/// tan(half angle of view) on each axis, and the phone's own angle cancels out. So when the shot's camera, recording
/// mode, lens, focal length or aspect ratio change after the photo was taken, the new frame is the saved one scaled,
/// about its centre, by tan(new half angle) / tan(old half angle), width and height separately.
///
/// This needs the settings the photo was taken with; older photos keep the frame as captured. Nothing is invented:
/// the part of a crop outside the photo is padding (drawn dark), never picture.
public enum ReferenceCrop {
    public enum Basis: Sendable {
        /// The frame saved with the photo (the shot's settings are the same, or the photo's are unknown).
        case captured
        /// Recalculated from the photo's capture settings for the shot's current settings.
        case recalculated
        /// No frame was saved with the photo: the whole photo.
        case noFrame
    }

    /// What a reference photo stores (the app's ShotReference, without the storage).
    public struct Photo: Sendable {
        public var id: String
        public var date: Date
        public var frameX: Double?, frameY: Double?, frameWidth: Double?, frameHeight: Double?
        public var cameraId: String?, sensorModeId: String?, lensId: String?, focalLength: String?, aspectRatio: String?
        public init(id: String, date: Date, frameX: Double? = nil, frameY: Double? = nil, frameWidth: Double? = nil, frameHeight: Double? = nil,
                    cameraId: String? = nil, sensorModeId: String? = nil, lensId: String? = nil,
                    focalLength: String? = nil, aspectRatio: String? = nil) {
            self.id = id; self.date = date
            self.frameX = frameX; self.frameY = frameY; self.frameWidth = frameWidth; self.frameHeight = frameHeight
            self.cameraId = cameraId; self.sensorModeId = sensorModeId; self.lensId = lensId
            self.focalLength = focalLength; self.aspectRatio = aspectRatio
        }
    }

    public struct Result: Equatable, Sendable {
        /// The crop as fractions of the photo (may extend past 0...1: that part is padding).
        public var frame: ScreenRect
        public var basis: Basis

        /// Part of the crop lies outside the photo (the phone couldn't see it).
        public var needsPadding: Bool {
            frame.x < -ReferenceCrop.eps || frame.y < -ReferenceCrop.eps || frame.x + frame.width > 1 + ReferenceCrop.eps || frame.y + frame.height > 1 + ReferenceCrop.eps
        }

        /// The part of the photo inside the crop (fractions of the photo), or nil if they don't overlap.
        public var photoPart: ScreenRect? {
            let l = max(frame.x, 0), t = max(frame.y, 0)
            let r = min(frame.x + frame.width, 1), b = min(frame.y + frame.height, 1)
            return r - l > ReferenceCrop.eps && b - t > ReferenceCrop.eps ? ScreenRect(x: l, y: t, width: r - l, height: b - t) : nil
        }

        /// Width / height of the crop in pixels, for a photo of `photoWidth` × `photoHeight`.
        public func aspect(photoWidth: Int, photoHeight: Int) -> Double {
            frame.width * Double(photoWidth) / (frame.height * Double(photoHeight))
        }
    }

    static let eps = 1e-6

    /// The crop for `photo` and the shot's current cinema frame (`now`, nil when the shot's numbers are invalid).
    public static func forShot(_ photo: Photo, now: ReferenceFrame?) -> Result {
        guard let saved = savedFrame(photo) else { return Result(frame: ScreenRect(x: 0, y: 0, width: 1, height: 1), basis: .noFrame) }
        guard let then = captureReference(photo), let now else { return Result(frame: saved, basis: .captured) }
        return Result(frame: rescale(saved, from: then, to: now), basis: same(then, now) ? .captured : .recalculated)
    }

    /// The photo to show for a shot (thumbnails, viewfinder, PDF): the newest one taken at the shot's current framing
    /// (exactly framed, full sharpness), otherwise the newest. nil when there are no photos.
    public static func best(_ photos: [Photo], now: ReferenceFrame?) -> Photo? {
        let newestFirst = photos.sorted { $0.date > $1.date }
        guard let now else { return newestFirst.first }
        return newestFirst.first { p in
            savedFrame(p) != nil && (captureReference(p).map { same($0, now) } ?? false)
        } ?? newestFirst.first
    }

    /// The saved frame, if it is complete and usable.
    public static func savedFrame(_ p: Photo) -> ScreenRect? {
        guard let x = p.frameX, let y = p.frameY, let w = p.frameWidth, let h = p.frameHeight else { return nil }
        guard [x, y, w, h].allSatisfy({ $0.isFinite }), w > 0, h > 0 else { return nil }
        return ScreenRect(x: x, y: y, width: w, height: h)
    }

    /// The cinema frame the photo was taken with, from its stored settings; nil when they're missing or unknown.
    public static func captureReference(_ p: Photo) -> ReferenceFrame? {
        guard let camera = p.cameraId.flatMap({ Catalog.camera(id: $0) }),
              let lens = p.lensId.flatMap({ Catalog.lens(id: $0) }),
              let focal = p.focalLength.flatMap({ ShotPresets.focalValue($0) }),
              let aspect = p.aspectRatio.flatMap({ ShotPresets.aspectValue($0) }) else { return nil }
        return Framing.reference(camera: camera.using(modeId: p.sensorModeId), lens: lens, focalLengthMm: focal, aspectRatio: aspect)
    }

    /// `frame` (drawn for `from`) scaled about its centre to show `to`.
    public static func rescale(_ frame: ScreenRect, from: ReferenceFrame, to: ReferenceFrame) -> ScreenRect {
        guard from.tanHalfH > 0, from.tanHalfV > 0, to.tanHalfH > 0, to.tanHalfV > 0 else { return frame }
        let w = frame.width * to.tanHalfH / from.tanHalfH
        let h = frame.height * to.tanHalfV / from.tanHalfV
        return ScreenRect(x: frame.midX - w / 2, y: frame.midY - h / 2, width: w, height: h)
    }

    public static func same(_ a: ReferenceFrame, _ b: ReferenceFrame) -> Bool {
        abs(a.tanHalfH / b.tanHalfH - 1) < 1e-9 && abs(a.tanHalfV / b.tanHalfV - 1) < 1e-9
    }

    /// Pixel rectangle (left, top, right, bottom).
    public struct IntRect: Equatable, Sendable {
        public var left: Int, top: Int, right: Int, bottom: Int
        public init(left: Int, top: Int, right: Int, bottom: Int) { self.left = left; self.top = top; self.right = right; self.bottom = bottom }
        public var width: Int { right - left }
        public var height: Int { bottom - top }
    }

    /// Cutting the crop out of a photo: an output image of `outWidth` × `outHeight` (the crop's shape, at most
    /// `maxLongSide` on its long side), filled dark, with the photo pixels `src` drawn into `dst`.
    /// `dst` is the whole output unless the crop extends past the photo.
    public struct PixelPlan: Equatable, Sendable {
        public var outWidth: Int, outHeight: Int
        public var src: IntRect?, dst: IntRect?
    }

    private static func round(_ v: Double) -> Int { Int((v + 0.5).rounded(.down)) }

    public static func pixelPlan(_ crop: ScreenRect, photoWidth: Int, photoHeight: Int, maxLongSide: Int = 1600) -> PixelPlan {
        precondition(photoWidth > 0 && photoHeight > 0)
        let pw = Double(photoWidth), ph = Double(photoHeight)
        // Crop size in photo pixels, then scaled down to the output size (never up).
        let cw = crop.width * pw, ch = crop.height * ph
        let scale = min(1, Double(maxLongSide) / max(cw, ch))
        let outW = max(1, round(cw * scale)), outH = max(1, round(ch * scale))
        // The photo pixels inside the crop.
        let l = max(crop.x, 0), t = max(crop.y, 0)
        let r = min(crop.x + crop.width, 1), b = min(crop.y + crop.height, 1)
        if r - l <= eps || b - t <= eps { return PixelPlan(outWidth: outW, outHeight: outH, src: nil, dst: nil) }
        func clamp(_ v: Int, _ lo: Int, _ hi: Int) -> Int { min(max(v, lo), hi) }
        let src = IntRect(left: clamp(round(l * pw), 0, photoWidth - 1), top: clamp(round(t * ph), 0, photoHeight - 1),
                          right: clamp(round(r * pw), 1, photoWidth), bottom: clamp(round(b * ph), 1, photoHeight))
        // Where they go in the output (fractions of the crop → output pixels).
        func ox(_ v: Double) -> Int { clamp(round((v - crop.x) / crop.width * Double(outW)), 0, outW) }
        func oy(_ v: Double) -> Int { clamp(round((v - crop.y) / crop.height * Double(outH)), 0, outH) }
        let dst = IntRect(left: ox(l), top: oy(t), right: max(ox(r), ox(l) + 1), bottom: max(oy(b), oy(t) + 1))
        return PixelPlan(outWidth: outW, outHeight: outH, src: src, dst: dst)
    }
}
