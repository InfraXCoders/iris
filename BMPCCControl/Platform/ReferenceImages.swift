import SwiftUI
import ImageIO
import CoreImage
import CoreImage.CIFilterBuiltins
import RecceKit

extension ShotReference {
    /// What the crop maths needs from this photo.
    var cropPhoto: ReferenceCrop.Photo {
        ReferenceCrop.Photo(id: id, date: date, frameX: frameX, frameY: frameY, frameWidth: frameWidth, frameHeight: frameHeight,
                            cameraId: cameraId, sensorModeId: sensorModeId, lensId: lensId, focalLength: focalLength, aspectRatio: aspectRatio)
    }
}

extension RecceShot {
    /// The photo to show for this shot: the newest taken at its current framing, otherwise the newest.
    var bestReference: ShotReference? {
        guard let best = ReferenceCrop.best(references.map(\.cropPhoto), now: reference) else { return nil }
        return references.first { $0.id == best.id }
    }

    /// Where the frame falls in `ref` for this shot's current settings.
    func crop(of ref: ShotReference) -> ReferenceCrop.Result { ReferenceCrop.forShot(ref.cropPhoto, now: reference) }
}

/// Reference photos cut to the cinema frame, for the shot's current settings (`ReferenceCrop`): what the selected
/// camera, lens and aspect ratio would show. The part of a frame the phone couldn't see is dark padding, never picture.
/// Used by the shot screen, the compare screen, thumbnails and the PDF, so all of them show the same crop.
enum ReferenceImages {
    /// The colour of the part of the frame the phone didn't see (#0C0E14).
    static let padding = Color(red: 0.047, green: 0.055, blue: 0.078)
    private static let paddingCG = CGColor(srgbRed: 0.047, green: 0.055, blue: 0.078, alpha: 1)

    private final class Box { let image: CGImage; init(_ i: CGImage) { image = i } }
    private static let cache: NSCache<NSString, Box> = {
        let c = NSCache<NSString, Box>()
        c.totalCostLimit = 24 * 1024 * 1024
        return c
    }()
    private static let ciContext = CIContext()

    /// Everything a crop needs, read from the models on the main thread (so the work can go to the background).
    struct Request: Sendable, Hashable {
        let url: URL
        let frame: ScreenRect
        let maxSide: Int
        let lutId: String?
        let lutInput: LutInput

        func hash(into h: inout Hasher) { h.combine(key) }
        static func == (a: Request, b: Request) -> Bool { a.key == b.key }
        var key: String { "\(url.lastPathComponent)@\(maxSide):\(frame.x),\(frame.y),\(frame.width),\(frame.height)|\(lutId ?? "-")|\(lutInput.rawValue)" }
    }

    @MainActor static func request(_ ref: ShotReference, shot: RecceShot, maxSide: Int, lutId: String? = nil) -> Request {
        Request(url: ref.fileURL, frame: shot.crop(of: ref).frame, maxSide: maxSide, lutId: lutId, lutInput: LutFiles.input(lutId))
    }

    /// The photo cut to the frame (dark where the frame goes past it), at most `maxSide` px on its long side, optionally
    /// through a LUT; nil when the photo isn't on this device. Decodes the photo: call off the main thread.
    static func cropped(_ r: Request) -> CGImage? {
        let key = r.key as NSString
        if let hit = cache.object(forKey: key) { return hit.image }
        let f = r.frame
        // Decode enough of the photo for a sharp crop (a 135mm frame is a small part of it), within memory limits.
        let decodeSide = min(3200, max(r.maxSide, Int(Double(r.maxSide) / max(min(f.width, f.height), 0.05))))
        guard let photo = load(r.url, maxSide: decodeSide), var out = render(photo, frame: f, maxSide: r.maxSide) else { return nil }
        if let id = r.lutId, let lut = LutFiles.load(id), let g = graded(out, lut: lut, input: r.lutInput) { out = g }
        cache.setObject(Box(out), forKey: key, cost: out.bytesPerRow * out.height)
        return out
    }

    /// The whole photo, upright, at most `maxSide` px, optionally through a LUT (for "Full photo").
    static func full(_ url: URL, maxSide: Int, lutId: String?, input: LutInput) -> CGImage? {
        guard let photo = load(url, maxSide: maxSide) else { return nil }
        if let id = lutId, let lut = LutFiles.load(id) { return graded(photo, lut: lut, input: input) ?? photo }
        return photo
    }

    /// The photo's upright size in pixels (orientation applied), read without decoding it.
    static func photoSize(_ url: URL) -> CGSize? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let o = p[kCGImagePropertyOrientation] as? Int ?? 1
        return o >= 5 ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }

    /// Decodes the photo upright, at most `maxSide` px on its long side.
    static func load(_ url: URL, maxSide: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    /// Cuts `frame` (fractions of `photo`, may extend past it) out of `photo`, dark where it extends past.
    static func render(_ photo: CGImage, frame: ScreenRect, maxSide: Int) -> CGImage? {
        let plan = ReferenceCrop.pixelPlan(frame, photoWidth: photo.width, photoHeight: photo.height, maxLongSide: maxSide)
        guard let ctx = CGContext(data: nil, width: plan.outWidth, height: plan.outHeight, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(paddingCG)
        ctx.fill(CGRect(x: 0, y: 0, width: plan.outWidth, height: plan.outHeight))
        if let s = plan.src, let d = plan.dst,
           let part = photo.cropping(to: CGRect(x: s.left, y: s.top, width: s.width, height: s.height)) {
            ctx.interpolationQuality = .high
            // Core Graphics counts y from the bottom.
            ctx.draw(part, in: CGRect(x: d.left, y: plan.outHeight - d.bottom, width: d.width, height: d.height))
        }
        return ctx.makeImage()
    }

    /// One line saying where the crop comes from (shown under previews and in the PDF), or nil when nothing to say.
    @MainActor static func basisText(_ ref: ShotReference, shot: RecceShot, crop: ReferenceCrop.Result) -> String? {
        switch crop.basis {
        case .noFrame: return "No frame was saved with this photo: whole photo shown"
        case .recalculated:
            return "Frame recalculated for \(shot.focalLength) · \(shot.aspectRatio) (photo taken at \(ref.focalLength ?? "?") · \(ref.aspectRatio ?? "?"))"
        case .captured:
            return ref.focalLength == nil && (ref.frameWidth ?? 0) > 0 ? "Frame as captured (this older photo didn't save its lens settings)" : nil
        }
    }

    // MARK: LUT on photos

    private static func graded(_ image: CGImage, lut: Lut3D, input: LutInput) -> CGImage? {
        let (size, data) = cube(lut, input: input)
        let f = CIFilter.colorCube()
        f.inputImage = CIImage(cgImage: image)
        f.cubeDimension = Float(size)
        f.cubeData = data
        guard let out = f.outputImage else { return nil }
        return ciContext.createCGImage(out, from: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }

    /// The LUT (after the input transform) as a Core Image colour cube (same as the live picture's).
    private static func cube(_ lut: Lut3D, input: LutInput) -> (Int, Data) {
        let unitDomain = lut.domainMin == [0, 0, 0] && lut.domainMax == [1, 1, 1]
        let floats: [Float]
        let size: Int
        if input == .rec709 && unitDomain && lut.size <= 64 {
            size = lut.size
            floats = lut.cubeRGBA()
        } else {
            size = input == .rec709 ? 64 : 48
            var out = [Float](repeating: 1, count: size * size * size * 4)
            let n = Float(size - 1)
            var o = 0
            for b in 0..<size { for g in 0..<size { for r in 0..<size {
                var v = (Float(r) / n, Float(g) / n, Float(b) / n)
                if input == .bmdFilmGen5 { v = InputTransform.displayToGen5(v.0, v.1, v.2) }
                let x = lut.apply(v.0, v.1, v.2)
                out[o] = min(max(x.0, 0), 1); out[o + 1] = min(max(x.1, 0), 1); out[o + 2] = min(max(x.2, 0), 1)
                o += 4
            } } }
            floats = out
        }
        return (size, floats.withUnsafeBufferPointer { Data(buffer: $0) })
    }
}

/// A reference photo cut to the shot's frame, at the frame's own shape; dark while it loads and where the phone
/// couldn't see.
struct CroppedReferenceImage: View {
    let request: ReferenceImages.Request
    /// Width / height of the crop (known before the picture is ready).
    let aspect: CGFloat
    @State private var image: CGImage?

    var body: some View {
        ReferenceImages.padding
            .aspectRatio(aspect, contentMode: .fit)
            .overlay {
                if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
            }
            .task(id: request) {
                let r = request
                image = await Task.detached(priority: .userInitiated) { ReferenceImages.cropped(r) }.value
            }
    }
}
