import Foundation

/// Blackmagic camera control over Bluetooth LE (Pocket 4K/6K/6K G2/6K Pro, Cinema Camera 6K, URSA…), same as the
/// Android app's Bmd.
///
/// The camera exposes one GATT service; commands use Blackmagic's SDI Camera Control Protocol:
///   header  [destination, length, command id (0 = change configuration), reserved]
///   command [category, parameter, data type, operation (0 = assign, 1 = offset)] + data
/// padded with zeros to a multiple of 4 bytes. `length` counts the command bytes without padding.
/// All numbers are little-endian; fixed16 is a signed 5.11 fixed-point number (value × 2048).
public enum Bmd {
    public static let service = "291D567A-6D75-11E6-8B77-86F30CA893D3"
    /// Phone → camera commands (write).
    public static let outgoingControl = "5DD3465F-1AEE-4299-8493-D2ECA2F8E1BB"
    /// Camera → phone state updates (notify).
    public static let incomingControl = "B864E140-76A0-416A-BF30-5876504537D9"
    public static let timecodeCharacteristic = "6D8F2110-86F1-41BF-9AFB-451D87E976C8"
    /// Camera status flags (notify); write 0x01 to power the camera on.
    public static let cameraStatus = "7FE8691D-95DC-4FC5-8ABD-CA74E4B8B3FB"
    public static let deviceName = "FFAC0C52-C9FB-41A0-B063-CC76282EB89C"
    public static let broadcast: UInt8 = 0xFF

    public enum DataType: UInt8, Sendable {
        case void = 0, int8 = 1, int16 = 2, int32 = 3, int64 = 4, string = 5, fixed16 = 128
    }

    public struct Command: Equatable, Sendable {
        public var category: UInt8
        public var parameter: UInt8
        public var type: DataType
        public var operation: UInt8
        public var data: [UInt8]
        public init(_ category: UInt8, _ parameter: UInt8, _ type: DataType, operation: UInt8 = 0, data: [UInt8] = []) {
            self.category = category; self.parameter = parameter; self.type = type; self.operation = operation; self.data = data
        }

        public func int8(_ i: Int = 0) -> Int { i < data.count ? Int(Int8(bitPattern: data[i])) : 0 }
        public func int16(_ i: Int = 0) -> Int {
            guard data.count >= i * 2 + 2 else { return 0 }
            return Int(Int16(bitPattern: UInt16(data[i * 2]) | UInt16(data[i * 2 + 1]) << 8))
        }
        public func int32(_ i: Int = 0) -> Int {
            guard data.count >= i * 4 + 4 else { return 0 }
            let v = UInt32(data[i * 4]) | UInt32(data[i * 4 + 1]) << 8 | UInt32(data[i * 4 + 2]) << 16 | UInt32(data[i * 4 + 3]) << 24
            return Int(Int32(bitPattern: v))
        }
        public func fixed16(_ i: Int = 0) -> Double { Double(int16(i)) / 2048 }
    }

    // MARK: encoding

    public static func encode(_ c: Command, destination: UInt8 = broadcast) -> [UInt8] {
        let length = 4 + c.data.count
        let padded = (length + 3) / 4 * 4
        var out = [UInt8](repeating: 0, count: 4 + padded)
        out[0] = destination; out[1] = UInt8(length); out[2] = 0; out[3] = 0
        out[4] = c.category; out[5] = c.parameter; out[6] = c.type.rawValue; out[7] = c.operation
        for (i, b) in c.data.enumerated() { out[8 + i] = b }
        return out
    }

    static func le16(_ v: [Int]) -> [UInt8] { v.flatMap { x in [UInt8(truncatingIfNeeded: x), UInt8(truncatingIfNeeded: x >> 8)] } }
    static func le32(_ v: Int) -> [UInt8] { [0, 8, 16, 24].map { UInt8(truncatingIfNeeded: v >> $0) } }
    public static func toFixed16(_ v: Double) -> Int { min(max(Int((v * 2048).rounded()), -32768), 32767) }
    static func fx(_ v: Double...) -> [UInt8] { le16(v.map(toFixed16)) }

    /// Record (transport mode 2) or stop (preview, mode 0).
    public static func record(_ on: Bool) -> Command { Command(10, 1, .int8, data: [on ? 2 : 0, 0, 0, 0, 0]) }
    public static func iso(_ iso: Int) -> Command { Command(1, 14, .int32, data: le32(iso)) }
    /// Shutter angle in degrees (sent ×100).
    public static func shutterAngle(_ degrees: Double) -> Command { Command(1, 11, .int32, data: le32(Int((degrees * 100).rounded()))) }
    public static func whiteBalance(_ kelvin: Int, tint: Int = 0) -> Command { Command(1, 2, .int16, data: le16([kelvin, tint])) }
    public static func autoWhiteBalance() -> Command { Command(1, 3, .void) }
    /// Aperture as an f-number; sent as aperture value AV where f = sqrt(2^AV).
    public static func aperture(_ fNumber: Double) -> Command { Command(0, 2, .fixed16, data: fx(apertureValue(fNumber))) }
    public static func autoAperture() -> Command { Command(0, 5, .void) }
    /// Focus position 0 (near) … 1 (far), or an offset when `relative`.
    public static func focus(_ v: Double, relative: Bool = false) -> Command {
        Command(0, 0, .fixed16, operation: relative ? 1 : 0, data: fx(relative ? v : min(max(v, 0), 1)))
    }
    public static func autoFocus() -> Command { Command(0, 1, .void) }
    /// Built-in ND filter in stops (0, 2, 4, 6 on cameras that have one).
    public static func ndStops(_ stops: Double) -> Command { Command(1, 16, .fixed16, data: fx(stops)) }
    /// Monitor LUT shown on the camera's screen (1.15): which LUT and whether it is on.
    public static func displayLut(_ lut: Lut, enabled: Bool? = nil) -> Command {
        Command(1, 15, .int8, data: [UInt8(lut.rawValue), (enabled ?? (lut != .none)) ? 1 : 0])
    }
    /// Recording format (1.9). Send back what the camera reported with a new rate.
    public static func recordingFormat(fileFps: Int, sensorFps: Int, width: Int, height: Int, flags: Int) -> Command {
        Command(1, 9, .int16, data: le16([fileFps, sensorFps, width, height, flags]))
    }

    public enum Lut: Int, CaseIterable, Sendable {
        case none = 0, custom = 1, filmToVideo = 2, filmToExtended = 3
        public var label: String {
            switch self {
            case .none: return "Off"
            case .custom: return "Custom"
            case .filmToVideo: return "Film to Video"
            case .filmToExtended: return "Film to Extended Video"
            }
        }
    }

    public static func apertureValue(_ f: Double) -> Double { 2 * log(f) / log(2) }
    public static func fNumber(_ av: Double) -> Double { pow(2, av).squareRoot() }

    // MARK: decoding

    /// Splits one notification into commands (a packet may carry several).
    public static func parse(_ bytes: [UInt8]) -> [Command] {
        var out: [Command] = []
        var i = 0
        while i + 8 <= bytes.count {
            let length = Int(bytes[i + 1])
            if length < 4 || i + 4 + length > bytes.count { break }
            if let type = DataType(rawValue: bytes[i + 6]), bytes[i + 2] == 0 {
                out.append(Command(bytes[i + 4], bytes[i + 5], type, operation: bytes[i + 7], data: Array(bytes[(i + 8)..<(i + 4 + length)])))
            }
            i += 4 + (length + 3) / 4 * 4
        }
        return out
    }

    /// What the camera reported.
    public enum Update: Equatable, Sendable {
        case iso(Int)
        case shutterAngle(Double)
        case shutterSpeed(Int)
        case whiteBalance(kelvin: Int, tint: Int)
        case aperture(Double)
        case focus(Double)
        case nd(Double)
        case recording(Bool)
        case format(fps: Int, width: Int, height: Int, sensorFps: Int, flags: Int)
        case displayLut(Lut, enabled: Bool)
        case battery(Int)
        case zoom(Int)
    }

    public static func decode(_ c: Command) -> Update? {
        switch (c.category, c.parameter) {
        case (1, 14): return .iso(c.int32())
        case (1, 11): return .shutterAngle(Double(c.int32()) / 100)
        case (1, 12): return .shutterSpeed(c.int32())
        case (1, 2): return .whiteBalance(kelvin: c.int16(0), tint: c.int16(1))
        case (0, 2): return .aperture(fNumber(c.fixed16()))
        case (0, 0): return .focus(c.fixed16())
        case (1, 16): return .nd(c.fixed16())
        case (10, 1): return .recording(c.int8(0) == 2)
        case (1, 9): return .format(fps: c.int16(0), width: c.int16(2), height: c.int16(3), sensorFps: c.int16(1), flags: c.int16(4))
        case (1, 15): return .displayLut(Lut(rawValue: c.int8(0)) ?? .none, enabled: c.int8(1) != 0)
        case (9, 0):
            guard c.type == .int16, c.data.count >= 4, (0...100).contains(c.int16(1)) else { return nil }
            return .battery(c.int16(1))
        case (0, 7): return .zoom(c.int16())
        default: return nil
        }
    }

    /// Timecode notification: little-endian BCD frames, seconds, minutes, hours (hours' top bit = drop frame).
    public static func timecode(_ b: [UInt8]) -> String? {
        guard b.count >= 4 else { return nil }
        func bcd(_ x: UInt8) -> Int { Int((x >> 4) & 0x0F) * 10 + Int(x & 0x0F) }
        return String(format: "%02d:%02d:%02d:%02d", bcd(b[3] & 0x3F), bcd(b[2]), bcd(b[1]), bcd(b[0]))
    }

    /// Camera status flags.
    public struct Status: Equatable, Sendable {
        public var raw: Int
        public init(_ raw: Int) { self.raw = raw }
        public var poweredOn: Bool { raw & 0x01 != 0 }
        public var connected: Bool { raw & 0x02 != 0 }
        public var paired: Bool { raw & 0x04 != 0 }
        public var ready: Bool { raw & 0x20 != 0 }
    }

    /// "ND 0.6 (2 stops)" or "None", as in the shot settings.
    public static func ndPreset(_ stops: Double) -> String {
        if stops < 0.5 { return "None" }
        let s = Int(stops.rounded())
        return String(format: "ND %.1f (%d stop%@)", Double(s) * 0.3, s, s == 1 ? "" : "s")
    }
}
