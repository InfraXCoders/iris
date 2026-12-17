import Foundation
import CoreBluetooth
import RecceKit

/// Bluetooth link to a Blackmagic camera (as on Android): scan, connect, pair (iOS asks for the 6-digit PIN the
/// camera shows when it first subscribes), then send commands and receive the camera's settings, record state and
/// timecode. One shared link, observed by the screens.
@MainActor
final class CameraLink: NSObject, ObservableObject {
    static let shared = CameraLink()

    enum Phase: Equatable {
        case idle, scanning, connecting, settingUp, connected
        var label: String {
            switch self {
            case .idle: return "Not connected"
            case .scanning: return "Searching for cameras…"
            case .connecting: return "Connecting…"
            case .settingUp: return "Setting up… (enter the PIN shown on the camera if asked)"
            case .connected: return "Connected"
            }
        }
    }

    struct Found: Identifiable, Equatable {
        let id: UUID
        var name: String
        var rssi: Int
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var error: String?
    @Published private(set) var cameraName: String?
    @Published private(set) var found: [Found] = []
    @Published private(set) var connectingId: UUID?

    // What the camera reports.
    @Published private(set) var recording = false
    @Published private(set) var timecode: String?
    @Published private(set) var iso: Int?
    @Published private(set) var shutterAngle: Double?
    @Published private(set) var whiteBalance: Int?
    @Published private(set) var tint: Int?
    @Published private(set) var fNumber: Double?
    @Published private(set) var focus: Double?
    @Published private(set) var ndStops: Double?
    @Published private(set) var fps: Int?
    @Published private(set) var resolution: (width: Int, height: Int)?
    @Published private(set) var battery: Int?
    @Published private(set) var lut: Bmd.Lut?
    @Published private(set) var status: Bmd.Status?
    /// Last recording format the camera reported, so a new frame rate can be sent with the same size and flags.
    private var format: (fps: Int, width: Int, height: Int, flags: Int)?

    var isConnected: Bool { phase == .connected }
    var canSetFps: Bool { format != nil }

    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var peripheral: CBPeripheral?
    private var outgoing: CBCharacteristic?
    private var statusChar: CBCharacteristic?
    private var pendingSubscriptions = 0
    private var scanStop: Task<Void, Never>?

    private let uService = CBUUID(string: Bmd.service)
    private let uOut = CBUUID(string: Bmd.outgoingControl)
    private let uIn = CBUUID(string: Bmd.incomingControl)
    private let uTc = CBUUID(string: Bmd.timecodeCharacteristic)
    private let uStatus = CBUUID(string: Bmd.cameraStatus)

    // MARK: scanning

    func startScan() {
        guard phase == .idle || phase == .scanning else { return }
        error = nil
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
        guard let c = central else { return }
        switch c.state {
        case .poweredOn: break
        case .unknown, .resetting:
            phase = .scanning      // starts when Bluetooth reports it is on (centralManagerDidUpdateState)
            return
        case .poweredOff: error = "Turn Bluetooth on."; phase = .idle; return
        case .unauthorized: error = "Allow Bluetooth for BMPCC Control in Settings › Privacy › Bluetooth."; phase = .idle; return
        default: error = "This device has no Bluetooth LE."; phase = .idle; return
        }
        found = []
        // Cameras already connected to this phone (paired before) first.
        for p in c.retrieveConnectedPeripherals(withServices: [uService]) {
            peripherals[p.identifier] = p
            found.append(Found(id: p.identifier, name: (p.name ?? "Camera") + " (paired)", rssi: 0))
        }
        c.scanForPeripherals(withServices: [uService], options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        phase = .scanning
        scanStop?.cancel()
        scanStop = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard let self, !Task.isCancelled, self.phase == .scanning else { return }
            self.stopScan()
        }
    }

    func stopScan() {
        central?.stopScan()
        scanStop?.cancel()
        if phase == .scanning { phase = .idle }
    }

    // MARK: connecting

    func connect(_ id: UUID) {
        guard let c = central, let p = peripherals[id] ?? c.retrievePeripherals(withIdentifiers: [id]).first else { return }
        stopScan()
        disconnectPeripheral()
        error = nil
        peripheral = p
        p.delegate = self
        cameraName = p.name ?? "Camera"
        connectingId = id
        phase = .connecting
        c.connect(p)
    }

    func disconnect() {
        disconnectPeripheral()
        phase = .idle
        recording = false
        timecode = nil
    }

    private func disconnectPeripheral() {
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        peripheral = nil; outgoing = nil; statusChar = nil; connectingId = nil
        format = nil; battery = nil; lut = nil
    }

    // MARK: commands

    func send(_ cmd: Bmd.Command) {
        guard isConnected, let p = peripheral, let c = outgoing else { return }
        p.writeValue(Data(Bmd.encode(cmd)), for: c, type: .withResponse)
    }

    func record(_ on: Bool) { send(Bmd.record(on)) }
    func sendIso(_ v: Int) { send(Bmd.iso(v)) }
    func sendShutterAngle(_ v: Double) { send(Bmd.shutterAngle(v)) }
    func sendWhiteBalance(_ k: Int) { send(Bmd.whiteBalance(k, tint: tint ?? 0)) }
    func autoWhiteBalance() { send(Bmd.autoWhiteBalance()) }
    func sendAperture(_ f: Double) { send(Bmd.aperture(f)) }
    func autoAperture() { send(Bmd.autoAperture()) }
    func sendFocus(_ v: Double) { send(Bmd.focus(v)) }
    func autoFocus() { send(Bmd.autoFocus()) }
    func sendNd(_ stops: Double) { send(Bmd.ndStops(stops)) }
    func sendLut(_ l: Bmd.Lut) { lut = l; send(Bmd.displayLut(l)) }
    /// Changes the project frame rate; needs the camera's current format first. False when it isn't known yet.
    @discardableResult func sendFps(_ newFps: Int) -> Bool {
        guard let f = format else { return false }
        send(Bmd.recordingFormat(fileFps: newFps, sensorFps: newFps, width: f.width, height: f.height, flags: f.flags))
        return true
    }

    // MARK: incoming

    fileprivate func received(_ uuid: CBUUID, _ value: [UInt8]) {
        switch uuid {
        case uTc: timecode = Bmd.timecode(value)
        case uStatus: status = value.first.map { Bmd.Status(Int($0)) }
        case uIn:
            for cmd in Bmd.parse(value) {
                switch Bmd.decode(cmd) {
                case .iso(let v): iso = v
                case .shutterAngle(let v): shutterAngle = v
                case .whiteBalance(let k, let t): whiteBalance = k; tint = t
                case .aperture(let f): fNumber = f
                case .focus(let v): focus = v
                case .nd(let v): ndStops = v
                case .recording(let r): recording = r
                case .format(let f, let w, let h, _, let flags):
                    format = (f, w, h, flags); fps = f; resolution = (w, h)
                case .displayLut(let l, let on): lut = on ? l : Bmd.Lut.none
                case .battery(let b): battery = b
                case .shutterSpeed, .zoom, nil: break
                }
            }
        default: break
        }
    }

    fileprivate func setUp(_ p: CBPeripheral, service: CBService) {
        let chars = service.characteristics ?? []
        outgoing = chars.first { $0.uuid == uOut }
        statusChar = chars.first { $0.uuid == uStatus }
        guard outgoing != nil else {
            error = "This device isn't a Blackmagic camera (no camera control)."
            disconnect(); return
        }
        // Subscribing makes iOS ask for the camera's PIN the first time (the characteristics are encrypted).
        let subscribe = chars.filter { [uStatus, uIn, uTc].contains($0.uuid) }
        pendingSubscriptions = subscribe.count
        for c in subscribe { p.setNotifyValue(true, for: c) }
        if subscribe.isEmpty { finishSetUp(p) }
    }

    fileprivate func subscribed(_ p: CBPeripheral, error e: Error?) {
        if let e {
            error = "Pairing didn't finish (\(e.localizedDescription)). Check the PIN on the camera and try again."
            disconnect(); return
        }
        pendingSubscriptions -= 1
        if pendingSubscriptions <= 0 { finishSetUp(p) }
    }

    private func finishSetUp(_ p: CBPeripheral) {
        if let s = statusChar { p.writeValue(Data([0x01]), for: s, type: .withResponse) }   // power on
        phase = .connected
        connectingId = nil
        error = nil
    }

    fileprivate func failed(_ text: String) {
        let wasConnected = phase == .connected
        disconnectPeripheral()
        if phase != .idle { error = wasConnected ? "The camera disconnected." : text }
        phase = .idle
        recording = false
    }
}

extension CameraLink: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            if central.state == .poweredOn, phase == .scanning, !central.isScanning { phase = .idle; startScan() }
            else if central.state != .poweredOn, phase == .scanning { stopScan(); startScan() }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? "Blackmagic camera"
        let id = p.identifier, r = RSSI.intValue
        MainActor.assumeIsolated {
            peripherals[id] = p
            if let i = found.firstIndex(where: { $0.id == id }) { found[i].rssi = r; found[i].name = name }
            else { found.append(Found(id: id, name: name, rssi: r)) }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        MainActor.assumeIsolated {
            phase = .settingUp
            p.discoverServices([uService])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { failed("Couldn't connect. Is the camera's Bluetooth on?") }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { if p.identifier == peripheral?.identifier { failed("Couldn't connect. Is the camera's Bluetooth on?") } }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard let s = p.services?.first(where: { $0.uuid == uService }) else {
                self.error = "This device isn't a Blackmagic camera (no camera control service)."
                disconnect(); return
            }
            p.discoverCharacteristics(nil, for: s)
        }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated { setUp(p, service: service) }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated { subscribed(p, error: error) }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard let v = c.value else { return }
        let bytes = [UInt8](v), uuid = c.uuid
        MainActor.assumeIsolated { received(uuid, bytes) }
    }
}
