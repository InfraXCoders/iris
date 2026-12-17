import Foundation

/// Choices for the Recce setup sheet (same as Android's QuickRecce): a few cameras as one-tap chips, a lens kind
/// (prime set, zoom, anamorphic) and a frame. A kind picks a sensible lens: the last one used of that kind, or a
/// maker-neutral set (the view of a spherical lens depends only on its focal length and the sensor).
public enum QuickRecce {
    public enum LensKind: String, CaseIterable, Sendable {
        case prime, zoom, anamorphic

        public var label: String {
            switch self {
            case .prime: return "Prime set"
            case .zoom: return "Zoom"
            case .anamorphic: return "Anamorphic"
            }
        }

        public static func of(_ lens: LensProfile) -> LensKind {
            if lens.isAnamorphic { return .anamorphic }
            if lens.isZoom { return .zoom }
            return .prime
        }
    }

    public static let generic = "Generic"
    public static let genericZoomId = "generic_zoom_14_135"
    public static let primeFocals: [Double] = [14, 18, 24, 35, 50, 85, 135]

    /// Maker-neutral lenses: a spherical prime set and a zoom. No T-stop or image circle (coverage unknown).
    public static let genericLenses: [LensProfile] = primeFocals.map { f in
        LensProfile(id: "generic_prime_\(Int(f))", manufacturer: generic, model: "Prime set \(ShotPresets.focalText(f))",
                    mount: .pl, lensType: .prime, focalLengthMin: f, focalLengthMax: f, availableFocalLengths: [f],
                    maximumAperture: 0, minimumFocusDistance: 0, imageCircleMm: 0, series: "Prime set",
                    mountNames: ["Any"], notes: "Any spherical prime of this focal length frames the same.")
    } + [
        LensProfile(id: genericZoomId, manufacturer: generic, model: "Zoom 14-135mm", mount: .pl, lensType: .zoom,
                    focalLengthMin: 14, focalLengthMax: 135, availableFocalLengths: primeFocals,
                    maximumAperture: 0, minimumFocusDistance: 0, imageCircleMm: 0,
                    mountNames: ["Any"], notes: "Any spherical zoom: shows the view at each focal length from 14 to 135mm."),
    ]

    /// One-tap camera chips (Blackmagic Pocket family) and their short labels.
    public static let quickCameras: [(id: String, label: String)] = [
        ("bmpcc_4k", "Pocket 4K"), ("bmpcc_6k", "6K"), ("bmpcc_6k_g2", "6K G2"), ("bmpcc_6k_pro", "6K Pro"),
    ]

    public static func chipLabel(_ camera: CameraProfile) -> String {
        quickCameras.first { $0.id == camera.id }?.label ?? shortName(camera)
    }

    /// "Pocket Cinema Camera 6K Pro" → "Pocket 6K Pro"; other cameras keep their model name.
    public static func shortName(_ camera: CameraProfile) -> String {
        camera.model.replacingOccurrences(of: "Pocket Cinema Camera", with: "Pocket").trimmingCharacters(in: .whitespaces)
    }

    public static let frames = ["16:9", "1.85:1", "2.39:1", "17:9", "4:3"]

    /// The lens to use for a kind: `last` when it is that kind, otherwise a default.
    public static func lens(for kind: LensKind, last: LensProfile?, all: [LensProfile] = Catalog.lenses) -> LensProfile {
        if let last, LensKind.of(last) == kind { return last }
        switch kind {
        case .prime:
            return all.first { $0.id == "generic_prime_35" } ?? all.first { !$0.isZoom && !$0.isAnamorphic } ?? all[0]
        case .zoom:
            return all.first { $0.id == genericZoomId } ?? all.first { $0.isZoom } ?? all[0]
        case .anamorphic:
            return all.filter { $0.isAnamorphic && $0.series == "Orion" }
                .min { abs($0.focalLengthMin - 40) < abs($1.focalLengthMin - 40) }
                ?? all.first { $0.isAnamorphic } ?? all[0]
        }
    }

    /// The focal length nearest `wanted` that the lens (or its prime set) offers.
    public static func nearestFocal(_ lens: LensProfile, wanted: Double, all: [LensProfile] = Catalog.lenses) -> Double {
        FocalOptions.focals(lens, all: all).min { abs($0 - wanted) < abs($1 - wanted) } ?? lens.focalLengthMin
    }

    /// A readable name for a lens choice: the set (series) rather than one focal length.
    public static func setName(_ lens: LensProfile) -> String {
        if lens.manufacturer == generic { return lens.isZoom ? "Any zoom · 14–135mm" : "Any prime set · 14–135mm" }
        if let s = lens.series, !lens.isZoom { return "\(lens.manufacturer) \(s)" }
        return lens.displayName
    }
}
