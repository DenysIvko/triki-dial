import CoreBluetooth
import Foundation

func trace(_ message: String) {
    if CommandLine.arguments.contains("--diagnostics") {
        print(Date(), message)
        fflush(stdout)
    }
}

final class Radio: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private static func uart(_ n: Int) -> CBUUID {
        CBUUID(string: "6E40000\(n)-B5A3-F393-E0A9-E50E24DCCA9E")
    }
    private let service = uart(1), rx = uart(2), tx = uart(3), led = uart(4)
    private let battery = CBUUID(string: "2A19"), firmware = CBUUID(string: "2A26")
    private var central: CBCentralManager!
    private var peer: CBPeripheral?
    private var light: CBCharacteristic?
    private var command: CBCharacteristic?
    private var decoder = Frames()
    private var deadline: Timer?
    private var paused = false
    private var driftOff: Double?
    private var lastPacket = 0.0
    private var savedID: String? {
        get { UserDefaults.standard.string(forKey: "controller") }
        set { UserDefaults.standard.set(newValue, forKey: "controller") }
    }

    var onState: (String, Bool) -> Void = { _, _ in }
    var onDetails: (String, String) -> Void = { _, _ in }
    var onSamples: ([Sample]) -> Void = { _ in }
    private var streaming = false

    private func state(_ message: String, live: Bool = false) {
        streaming = live
        trace(message)
        onState(message, live)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state != .poweredOn { reset() }
        switch central.state {
        case .poweredOn: scan()
        case .poweredOff: state("Turn on Bluetooth")
        case .unauthorized: state("Allow Bluetooth in System Settings")
        case .unsupported: state("Bluetooth LE unavailable")
        default: state("Starting Bluetooth...")
        }
    }

    private func scan() {
        guard !paused, peer == nil, central.state == .poweredOn else { return }
        state(
            driftOff != nil
                ? "Resting to save battery" : savedID == nil ? "Looking for Triki" : "Waiting for your Triki")
        central.scanForPeripherals(
            withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: driftOff != nil])
    }

    func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi: NSNumber
    ) {
        guard peer == nil, !paused else { return }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? ""
        guard name.range(of: #"(?i)^triki(\s*[0-9]+)?$"#, options: .regularExpression) != nil else { return }
        if let savedID, savedID != peripheral.identifier.uuidString { return }
        if let lastSeen = driftOff {
            let time = ProcessInfo.processInfo.systemUptime
            if time - lastSeen < 15 {
                driftOff = time
                return
            }
            driftOff = nil
        }
        trace("Triki discovered at \(rssi) dBm")
        central.stopScan()
        peer = peripheral
        state("Connecting to Triki")
        central.connect(peripheral)
        watchdog(10)
    }

    private func watchdog(_ seconds: Double) {
        deadline?.invalidate()
        deadline = Timer.scheduledTimer(withTimeInterval: seconds, repeats: streaming) { [weak self] _ in
            guard let self else { return }
            if !self.streaming || ProcessInfo.processInfo.systemUptime - self.lastPacket > 1 {
                self.fail("No data from Triki")
            }
        }
    }

    private func reset() {
        deadline?.invalidate()
        peer?.delegate = nil
        peer = nil
        light = nil
        command = nil
        decoder = Frames()
        streaming = false
    }

    private func fail(_ reason: String) {
        guard let p = peer else { return }
        reset()
        state(reason)
        central.cancelPeripheralConnection(p)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.scan() }
    }

    func sleepUntilWake() {
        driftOff = ProcessInfo.processInfo.systemUptime
        if let peer { central.cancelPeripheralConnection(peer) }
        reset()
        scan()
    }

    func pause(_ value: Bool, forget: Bool = false) {
        driftOff = nil
        paused = value
        if forget { savedID = nil }
        // On a new Mac the guide explains why we need Bluetooth before the
        // first Connect creates a manager and triggers the system prompt.
        guard let central else {
            if paused { state("Disconnected") }
            else {
                state("Starting Bluetooth...")
                self.central = CBCentralManager(delegate: self, queue: .main)
            }
            return
        }
        central.stopScan()
        if let peer { central.cancelPeripheralConnection(peer) }
        reset()
        if paused { state("Disconnected") } else { centralManagerDidUpdateState(central) }
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        if p === peer { fail("Could not connect") }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p === peer else { return }
        reset()
        scan()
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        guard p === peer else { return }
        p.delegate = self
        state("Reading controller")
        p.discoverServices([service, CBUUID(string: "180F"), CBUUID(string: "180A")])
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard p === peer else { return }
        guard let services = p.services, services.contains(where: { $0.uuid == service }) else {
            return fail("Missing Triki service")
        }
        for s in services {
            p.discoverCharacteristics(s.uuid == service ? [rx, tx, led] : [battery, firmware], for: s)
        }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard p === peer else { return }
        let chars = s.characteristics ?? []
        if s.uuid == service {
            light = chars.first { $0.uuid == led }
            command = chars.first { $0.uuid == rx }
            guard let notify = chars.first(where: { $0.uuid == tx }), command != nil else {
                return fail("Missing motion channel")
            }
            p.setNotifyValue(true, for: notify)
        } else {
            for c in chars where c.properties.contains(.read) { p.readValue(for: c) }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard p === peer, c.uuid == tx else { return }
        guard c.isNotifying, let command else { return fail("Motion unavailable") }
        if !streaming { state("Waiting for motion data") }
        // 16 g, 2000 degrees/second, 52 Hz.
        p.writeValue(
            Data([0x20, 16, 0, 0xd0, 7, 52, 0, 3]), for: command,
            type: command.properties.contains(.write) ? .withResponse : .withoutResponse)
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard p === peer, let data = c.value, error == nil else { return }
        if c.uuid == battery, let b = data.first, b <= 100 {
            onDetails("Battery", "\(b)%")
        } else if c.uuid == firmware {
            onDetails("Firmware", String(decoding: data.prefix(32), as: UTF8.self))
        } else if c.uuid == tx {
            let samples = decoder.decode(data)
            guard !samples.isEmpty else { return }
            lastPacket = ProcessInfo.processInfo.systemUptime
            if !streaming {
                savedID = p.identifier.uuidString
                state(p.name ?? "Triki", live: true)
                watchdog(1)
            }
            onSamples(samples)
        }
    }

    func blink() {
        guard let p = peer, let light else { return }
        p.writeValue(Data([1]), for: light, type: .withResponse)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            if self?.peer === p { p.writeValue(Data([0]), for: light, type: .withResponse) }
        }
    }
}
