import XCTest
@testable import RecceKit

/// Same checks as Android's BmdTests (examples from Blackmagic's Camera Control protocol document).
final class BmdTests: XCTestCase {
    private func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02X", $0) }.joined(separator: " ") }

    func testDocumentExamples() {
        XCTAssertEqual(hex(Bmd.encode(Bmd.autoFocus())), "FF 04 00 00 00 01 00 00")
        XCTAssertEqual(hex(Bmd.encode(Bmd.whiteBalance(4500, tint: 0))), "FF 08 00 00 01 02 02 00 94 11 00 00")
        XCTAssertEqual(hex(Bmd.encode(Bmd.Command(0, 8, .fixed16, operation: 1, data: [0x33, 0x01]))), "FF 06 00 00 00 08 80 01 33 01 00 00")
        XCTAssertEqual(Bmd.toFixed16(0.15), 307)
    }

    func testCommands() {
        // Record = transport mode 2 (the old Android app sent 1, which is Play).
        XCTAssertEqual(hex(Bmd.encode(Bmd.record(true))), "FF 09 00 00 0A 01 01 00 02 00 00 00 00 00 00 00")
        XCTAssertEqual(hex(Bmd.encode(Bmd.iso(800))), "FF 08 00 00 01 0E 03 00 20 03 00 00")
        XCTAssertEqual(hex(Bmd.encode(Bmd.shutterAngle(180))), "FF 08 00 00 01 0B 03 00 50 46 00 00")
        let ap = Bmd.encode(Bmd.aperture(2.8))
        XCTAssertEqual(hex(Array(ap[0..<8])), "FF 06 00 00 00 02 80 00")
        XCTAssertEqual(Bmd.fNumber(Bmd.parse(ap)[0].fixed16()), 2.8, accuracy: 0.01)
        XCTAssertEqual(hex(Bmd.encode(Bmd.ndStops(2))), "FF 06 00 00 01 10 80 00 00 10 00 00")
    }

    func testParseAndDecode() {
        let packet = Bmd.encode(Bmd.iso(1600)) + Bmd.encode(Bmd.shutterAngle(172.8)) + Bmd.encode(Bmd.whiteBalance(3200, tint: -5)) + Bmd.encode(Bmd.record(true))
        let cmds = Bmd.parse(packet)
        XCTAssertEqual(cmds.count, 4)
        XCTAssertEqual(Bmd.decode(cmds[0]), .iso(1600))
        XCTAssertEqual(Bmd.decode(cmds[1]), .shutterAngle(172.8))
        XCTAssertEqual(Bmd.decode(cmds[2]), .whiteBalance(kelvin: 3200, tint: -5))
        XCTAssertEqual(Bmd.decode(cmds[3]), .recording(true))
        XCTAssertTrue(Bmd.parse([1, 2, 3]).isEmpty)
    }

    func testTimecodeAndStatus() {
        XCTAssertEqual(Bmd.timecode([0x12, 0x45, 0x23, 0x01]), "01:23:45:12")
        let s = Bmd.Status(0x23)
        XCTAssertTrue(s.poweredOn && s.connected && s.ready)
        XCTAssertEqual(Bmd.ndPreset(2), "ND 0.6 (2 stops)")
        XCTAssertEqual(Bmd.ndPreset(0), "None")
        XCTAssertTrue(ShotPresets.ndFilters.contains(Bmd.ndPreset(4)))
    }

    func testLutFormatBattery() {
        XCTAssertEqual(hex(Bmd.encode(Bmd.displayLut(.filmToVideo))), "FF 06 00 00 01 0F 01 00 02 01 00 00")
        XCTAssertEqual(hex(Bmd.encode(Bmd.displayLut(.none))), "FF 06 00 00 01 0F 01 00 00 00 00 00")
        let fmt = Bmd.encode(Bmd.recordingFormat(fileFps: 25, sensorFps: 25, width: 6144, height: 3456, flags: 0))
        XCTAssertEqual(Bmd.decode(Bmd.parse(fmt)[0]), .format(fps: 25, width: 6144, height: 3456, sensorFps: 25, flags: 0))
        XCTAssertEqual(Bmd.decode(Bmd.parse(Bmd.encode(Bmd.displayLut(.filmToVideo)))[0]), .displayLut(.filmToVideo, enabled: true))
        let bat = Bmd.Command(9, 0, .int16, data: [0xE8, 0x1C, 87, 0, 7, 0])
        XCTAssertEqual(Bmd.decode(Bmd.parse(Bmd.encode(bat))[0]), .battery(87))
        XCTAssertNil(Bmd.decode(Bmd.Command(9, 0, .int16, data: [0, 0, 0xC8, 0])))
    }
}
