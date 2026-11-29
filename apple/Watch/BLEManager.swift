import CoreBluetooth
import Foundation

/// BLE central that finds the phone by service UUID, subscribes to TX and
/// keeps reconnecting. All callbacks run on the main queue.
final class BLEManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var status = "Starting"
    @Published var connected = false
    /// How many times an established link was lost, and why the last one went.
    @Published var drops = 0
    @Published var lastDrop = ""
    /// The last few drops, newest first, for the status page.
    @Published var dropLog: [String] = []

    var onFrame: ((UInt8, Data) -> Void)?
    var onConnected: (() -> Void)?

    private static let connectingText = "Connecting"
    /// Pairing waits for a tap on both devices, so setup gets a long time
    /// before it is called stuck.
    private static let setupSeconds = 60.0
    /// The phone is pinged when nothing was written to it for this long.
    private static let pingSeconds = 15.0

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var rxCharacteristic: CBCharacteristic?
    private var subscribeAttempts = 0
    private let parser = FrameParser()

    /// When the link came up, to report how long it lasted.
    private var connectedAt: Date?
    private var setupTimer: DispatchWorkItem?
    /// Connections in a row that never got as far as "connected".
    private var failedSetups = 0
    private var writeFailures = 0
    private var lastWriteAt = Date.distantPast
    /// The phone build on the other end answers pings (older ones do not).
    private var phoneAnswersPings = false
    private var pingTimer: Timer?

    override init() {
        super.init()
        parser.onFrame = { [weak self] type, payload in
            guard let self = self else { return }
            if type == Proto.alive { self.phoneAnswersPings = true }
            self.onFrame?(type, payload)
        }
        central = CBCentralManager(delegate: self, queue: .main)
        pingTimer = Timer.scheduledTimer(withTimeInterval: BLEManager.pingSeconds, repeats: true) { [weak self] _ in
            self?.ping()
        }
    }

    /// Call when the app comes to the foreground: restarts discovery if we are not connected.
    func ensureConnecting() {
        guard central.state == .poweredOn else { return }
        if connected, peripheral?.state != .connected {
            // watchOS tore the link down while the app was suspended and the
            // disconnect callback never arrived. Do not trust the stale flag.
            noteDrop("Closed by watchOS while the app was asleep")
            dropLink()
        }
        guard !connected else { return }
        if let known = peripheral {
            // Connected but not yet subscribed: setup is running. Searching
            // again now would only leave a scan running next to the live link;
            // the setup timer starts over if it stalls.
            if known.state == .connected { return }
            if known.state == .disconnected {
                central.connect(known, options: nil)
            }
        }
        if !central.isScanning {
            central.scanForPeripherals(withServices: [Proto.service], options: nil)
        }
        if status != BLEManager.connectingText {
            status = "Looking for the phone"
        }
    }

    func send(_ type: UInt8, json: [String: Any]) {
        guard let payload = try? JSONSerialization.data(withJSONObject: json) else { return }
        send(type, payload: payload)
    }

    func send(_ type: UInt8, payload: Data) {
        guard connected, let peripheral = peripheral, let characteristic = rxCharacteristic else { return }
        let writeType: CBCharacteristicWriteType =
            characteristic.properties.contains(.write) ? .withResponse : .withoutResponse
        let frame = Proto.frame(type, payload)
        // Never more than one packet per write. A longer write turns into a
        // "long write" of several round trips, and a phone that leaves its
        // last step unanswered makes watchOS close the link 30 seconds later.
        let limit = max(20, peripheral.maximumWriteValueLength(for: .withoutResponse))
        var offset = 0
        while offset < frame.count {
            let end = min(offset + limit, frame.count)
            peripheral.writeValue(frame.subdata(in: offset..<end), for: characteristic, type: writeType)
            offset = end
        }
        lastWriteAt = Date()
    }

    /// Asks the phone app for a sign of life when the link has been quiet.
    /// The write needs an answer from the app itself, so an app that was
    /// killed or frozen is noticed instead of leaving a link that looks fine
    /// and carries nothing.
    private func ping() {
        guard connected, phoneAnswersPings,
              Date().timeIntervalSince(lastWriteAt) >= BLEManager.pingSeconds - 1 else { return }
        send(Proto.ping, payload: Data())
    }

    private func noteDrop(_ reason: String) {
        drops += 1
        var text = reason
        if let since = connectedAt {
            text += ", up " + BLEManager.span(Date().timeIntervalSince(since))
        }
        lastDrop = text
        dropLog.insert(BLEManager.clock.string(from: Date()) + " " + text, at: 0)
        if dropLog.count > 6 {
            dropLog.removeLast(dropLog.count - 6)
        }
    }

    private func dropLink() {
        if connected { connected = false }
        rxCharacteristic = nil
        connectedAt = nil
        phoneAnswersPings = false
        writeFailures = 0
        setupTimer?.cancel()
        setupTimer = nil
        parser.reset()
    }

    /// Starts over when a connection is made but never becomes usable
    /// (service discovery or pairing that gets no answer).
    private func armSetupTimer() {
        setupTimer?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.connected,
                  let stuck = self.peripheral, stuck.state == .connected else { return }
            self.status = "Setup stalled, trying again"
            self.central.cancelPeripheralConnection(stuck)
        }
        setupTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + BLEManager.setupSeconds, execute: work)
    }

    /// After a connection that failed before it was usable: try again, a
    /// little later each time, so a phone that keeps refusing is not asked
    /// several times a second.
    private func retryAfterFailedSetup() {
        failedSetups += 1
        let wait = min(Double(failedSetups), 8)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            self?.ensureConnecting()
        }
    }

    /// The system's wording plus its error code, which says what kind of drop it was.
    private static func describe(_ error: Error?) -> String {
        guard let error = error as NSError? else { return "Closed on purpose" }
        let kind: String
        switch error.domain {
        case CBErrorDomain: kind = "CB"
        case CBATTErrorDomain: kind = "ATT"
        default: kind = error.domain
        }
        return "\(error.localizedDescription) [\(kind) \(error.code)]"
    }

    private static func span(_ seconds: TimeInterval) -> String {
        let total = Int(max(seconds, 0))
        if total < 60 { return "\(total) s" }
        if total < 3600 { return "\(total / 60) min \(total % 60) s" }
        return "\(total / 3600) h \(total % 3600 / 60) min"
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            ensureConnecting()
        case .poweredOff:
            dropLink()
            status = "Bluetooth is off"
        case .unauthorized:
            dropLink()
            status = "Bluetooth access not granted"
        case .unsupported:
            status = "Bluetooth LE not supported"
        default:
            dropLink()
            status = "Bluetooth not ready"
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard !connected else { return }
        if let old = self.peripheral, old.identifier != peripheral.identifier {
            // The phone rotates its BLE address, so it can show up as a new peripheral.
            central.cancelPeripheralConnection(old)
        }
        if self.peripheral?.identifier == peripheral.identifier,
           self.peripheral?.state == .connecting || self.peripheral?.state == .connected {
            return
        }
        self.peripheral = peripheral
        peripheral.delegate = self
        status = BLEManager.connectingText
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        central.stopScan()
        status = "Setting up"
        armSetupTimer()
        peripheral.discoverServices([Proto.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        dropLink()
        self.peripheral = nil
        status = "Could not connect, trying again"
        retryAfterFailedSetup()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        let wasUp = connected
        if wasUp {
            noteDrop(BLEManager.describe(error))
        }
        dropLink()
        status = "Phone link lost"
        if wasUp {
            ensureConnecting()
        } else {
            retryAfterFailedSetup()
        }
    }

    // MARK: CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        guard error == nil,
              let service = peripheral.services?.first(where: { $0.uuid == Proto.service }) else {
            // Without the service the link is useless. Drop it so the
            // disconnect handler starts a clean attempt instead of hanging here.
            status = "Phone service not found, trying again"
            central.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.discoverCharacteristics([Proto.tx, Proto.rx], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        guard error == nil, let characteristics = service.characteristics,
              let tx = characteristics.first(where: { $0.uuid == Proto.tx }) else {
            // Same as a missing service: start over rather than sit on a dead link.
            status = "Phone service incomplete, trying again"
            central.cancelPeripheralConnection(peripheral)
            return
        }
        rxCharacteristic = characteristics.first(where: { $0.uuid == Proto.rx })
        peripheral.setNotifyValue(true, for: tx)
    }

    /// The phone app restarted its Bluetooth service on a link that stayed
    /// up: everything found so far is void and has to be looked up again.
    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        guard peripheral.identifier == self.peripheral?.identifier,
              invalidatedServices.contains(where: { $0.uuid == Proto.service }) else { return }
        if connected {
            noteDrop("Phone restarted its Bluetooth service")
        }
        dropLink()
        status = "Setting up"
        armSetupTimer()
        peripheral.discoverServices([Proto.service])
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier,
              characteristic.uuid == Proto.tx else { return }
        if let error = error {
            // On an encrypted link the first attempt is refused until Bluetooth
            // pairing has been accepted on the watch and on the phone. Keep asking
            // for a while, then start over with a fresh connection.
            subscribeAttempts += 1
            lastDrop = "Pairing: " + BLEManager.describe(error)
            if subscribeAttempts > 10 {
                subscribeAttempts = 0
                status = "Pairing not finished, trying again"
                central.cancelPeripheralConnection(peripheral)
                return
            }
            status = "Waiting for Bluetooth pairing"
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self = self, !self.connected,
                      peripheral.identifier == self.peripheral?.identifier,
                      peripheral.state == .connected else { return }
                peripheral.setNotifyValue(true, for: characteristic)
            }
            return
        }
        if characteristic.isNotifying {
            guard !connected else { return }
            subscribeAttempts = 0
            failedSetups = 0
            writeFailures = 0
            setupTimer?.cancel()
            setupTimer = nil
            // A scan started while this connection was being set up must not
            // keep running next to it.
            if central.isScanning { central.stopScan() }
            parser.reset()
            phoneAnswersPings = false
            connectedAt = Date()
            lastWriteAt = Date()
            connected = true
            status = "Connected"
            onConnected?()
        } else if connected {
            // The subscription is gone on a link that is still up: nothing
            // would ever arrive. Start over.
            noteDrop("Phone stopped the data stream")
            dropLink()
            status = "Phone link lost"
            central.cancelPeripheralConnection(peripheral)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard characteristic.uuid == Proto.tx, let value = characteristic.value else { return }
        parser.feed(value)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard peripheral.identifier == self.peripheral?.identifier, connected else { return }
        guard let error = error else {
            writeFailures = 0
            return
        }
        // The phone app refuses what is written to it: it no longer knows this
        // link (it was restarted, or its service changed). A fresh connection
        // sorts that out; staying would look connected and carry nothing.
        writeFailures += 1
        if writeFailures >= 3 {
            noteDrop("Phone refused writes: " + BLEManager.describe(error))
            dropLink()
            status = "Phone stopped answering, reconnecting"
            central.cancelPeripheralConnection(peripheral)
        }
    }
}
