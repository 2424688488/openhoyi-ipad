import Foundation
import CoreBluetooth
import OpenHoyiCore

/// Discovered BLE peripheral classified by OpenHOYI's shared KMP classifier.
struct DiscoveredBleDevice: Identifiable, Equatable {
    let id: String // peripheral UUID string
    let name: String
    let rssi: Int
    let isCoffeeMachine: Bool
    let scaleProtocolId: String?
}

extension CBUUID {
    /// CoreBluetooth formats 16-bit SIG UUIDs as 4-char hex ("FFE0"); KMP DeviceSession expects full 128-bit lowercase UUIDs.
    var normalized128BitUUID: String {
        let raw = uuidString.lowercased()
        if raw.count == 4 {
            return "0000\(raw)-0000-1000-8000-00805f9b34fb"
        }
        if raw.count == 8 {
            return "\(raw)-0000-1000-8000-00805f9b34fb"
        }
        return raw
    }
}

/// One CoreBluetooth GATT driver instance per device role (Coffee / Scale), implementing KMP's IosGattTransport.
final class CoreBluetoothGattDriver: NSObject, IosGattTransport, CBPeripheralDelegate {
    enum Role { case coffee, scale }

    private struct PendingOp {
        enum Kind { case connect, discover, subscribe(String, String), write(String, String) }
        let generation: Int64
        let token: Int64
        let kind: Kind
    }

    let role: Role
    weak var central: CBCentralManager?
    var peripheralResolver: ((String) -> CBPeripheral?)?
    var onComplete: ((Int64, Int64, Bool, String, [IosCharacteristicInfo]) -> Void)?
    var onDisconnected: ((Int64, String) -> Void)?
    var onNotification: ((Int64, String, String, Data) -> Void)?
    var onLog: ((String) -> Void)?

    private var activePeripheral: CBPeripheral?
    private var generation: Int64 = 0
    private var pending: PendingOp?
    private var pendingServicesRemaining = 0

    init(role: Role) {
        self.role = role
        super.init()
    }

    func executeConnect(generation: Int64, token: Int64, address: String) -> Bool {
        guard let central, central.state == .poweredOn else {
            onLog?("[\(role)] Bluetooth not powered on")
            return false
        }
        guard pending == nil else { return false }
        guard let peripheral = peripheralResolver?(address) else {
            onLog?("[\(role)] Peripheral not found for \(address)")
            return false
        }
        self.generation = generation
        self.activePeripheral = peripheral
        peripheral.delegate = self
        self.pending = PendingOp(generation: generation, token: token, kind: .connect)
        central.connect(peripheral, options: nil)
        return true
    }

    func executeDiscover(generation: Int64, token: Int64) -> Bool {
        guard self.generation == generation, pending == nil, let p = activePeripheral else { return false }
        pending = PendingOp(generation: generation, token: token, kind: .discover)
        p.discoverServices(nil)
        return true
    }

    func executeSubscribe(
        generation: Int64,
        token: Int64,
        serviceUuid: String,
        characteristicUuid: String,
        indication: Bool
    ) -> Bool {
        guard self.generation == generation, pending == nil, let p = activePeripheral else { return false }
        guard let ch = findCharacteristic(in: p, service: serviceUuid, characteristic: characteristicUuid) else {
            return false
        }
        pending = PendingOp(
            generation: generation,
            token: token,
            kind: .subscribe(serviceUuid.lowercased(), characteristicUuid.lowercased())
        )
        p.setNotifyValue(true, for: ch)
        return true
    }

    func executeWrite(
        generation: Int64,
        token: Int64,
        serviceUuid: String,
        characteristicUuid: String,
        data: Data,
        withResponse: Bool
    ) -> Bool {
        guard self.generation == generation, pending == nil, let p = activePeripheral else { return false }
        guard data.count <= 20, let ch = findCharacteristic(in: p, service: serviceUuid, characteristic: characteristicUuid) else {
            return false
        }
        let writeType: CBCharacteristicWriteType = withResponse ? .withResponse : .withoutResponse
        // A full CoreBluetooth send buffer is a rejected dispatch, not a successful write.
        // Let the shared session retain its normal failure/unknown handling; never queue a
        // machine command here for an unbounded later retry.
        guard withResponse || p.canSendWriteWithoutResponse else { return false }
        guard data.count <= p.maximumWriteValueLength(for: writeType) else { return false }
        if withResponse {
            pending = PendingOp(
                generation: generation,
                token: token,
                kind: .write(serviceUuid.lowercased(), characteristicUuid.lowercased())
            )
            p.writeValue(data, for: ch, type: writeType)
        } else {
            p.writeValue(data, for: ch, type: writeType)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == generation else { return }
                self.onComplete?(generation, token, true, "", [])
            }
        }
        return true
    }

    func close(generation: Int64) {
        guard self.generation == generation else { return }
        pending = nil
        if let p = activePeripheral {
            activePeripheral = nil
            p.delegate = nil
            central?.cancelPeripheralConnection(p)
        }
    }

    // MARK: - Central Manager Forwarding (called on Main Thread)

    func handleDidConnect(_ peripheral: CBPeripheral) {
        guard peripheral == activePeripheral, let op = pending, case .connect = op.kind else { return }
        pending = nil
        onComplete?(op.generation, op.token, true, "", [])
    }

    func handleDidFailToConnect(_ peripheral: CBPeripheral, error: Error?) {
        guard peripheral == activePeripheral else { return }
        let gen = generation
        if let op = pending, case .connect = op.kind {
            pending = nil
            onComplete?(op.generation, op.token, false, error?.localizedDescription ?? "connect failed", [])
        } else {
            onDisconnected?(gen, error?.localizedDescription ?? "connect failed")
        }
    }

    func handleDidDisconnect(_ peripheral: CBPeripheral, error: Error?) {
        guard peripheral == activePeripheral else { return }
        let gen = generation
        activePeripheral = nil
        pending = nil
        onDisconnected?(gen, error?.localizedDescription ?? "BLE disconnected")
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, peripheral == self.activePeripheral, let op = self.pending, case .discover = op.kind else { return }
            if let error {
                self.pending = nil
                self.onComplete?(op.generation, op.token, false, error.localizedDescription, [])
                return
            }
            let services = peripheral.services ?? []
            if services.isEmpty {
                self.pending = nil
                self.onComplete?(op.generation, op.token, true, "", [])
                return
            }
            self.pendingServicesRemaining = services.count
            for s in services {
                peripheral.discoverCharacteristics(nil, for: s)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, peripheral == self.activePeripheral, let op = self.pending, case .discover = op.kind else { return }
            self.pendingServicesRemaining = max(0, self.pendingServicesRemaining - 1)
            if self.pendingServicesRemaining == 0 {
                self.pending = nil
                var infos: [IosCharacteristicInfo] = []
                for s in peripheral.services ?? [] {
                    let sUuid = s.uuid.normalized128BitUUID
                    for c in s.characteristics ?? [] {
                        let p = c.properties
                        infos.append(
                            IosCharacteristicInfo(
                                serviceUuid: sUuid,
                                characteristicUuid: c.uuid.normalized128BitUUID,
                                write: p.contains(.write),
                                writeWithoutResponse: p.contains(.writeWithoutResponse),
                                notify: p.contains(.notify),
                                indicate: p.contains(.indicate)
                            )
                        )
                    }
                }
                self.onComplete?(op.generation, op.token, true, "", infos)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, peripheral == self.activePeripheral, let op = self.pending,
                  case let .subscribe(svc, chr) = op.kind else { return }
            let sUuid = characteristic.service?.uuid.normalized128BitUUID ?? ""
            let cUuid = characteristic.uuid.normalized128BitUUID
            guard sUuid == svc && cUuid == chr else { return }
            self.pending = nil
            if let error {
                self.onComplete?(op.generation, op.token, false, error.localizedDescription, [])
            } else {
                self.onComplete?(op.generation, op.token, true, "", [])
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, peripheral == self.activePeripheral, let op = self.pending,
                  case let .write(svc, chr) = op.kind else { return }
            let sUuid = characteristic.service?.uuid.normalized128BitUUID ?? ""
            let cUuid = characteristic.uuid.normalized128BitUUID
            guard sUuid == svc && cUuid == chr else { return }
            self.pending = nil
            if let error {
                self.onComplete?(op.generation, op.token, false, error.localizedDescription, [])
            } else {
                self.onComplete?(op.generation, op.token, true, "", [])
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let value = characteristic.value, !value.isEmpty else { return }
        let sUuid = characteristic.service?.uuid.normalized128BitUUID ?? ""
        let cUuid = characteristic.uuid.normalized128BitUUID
        DispatchQueue.main.async { [weak self] in
            guard let self, peripheral == self.activePeripheral else { return }
            self.onNotification?(self.generation, sUuid, cUuid, value)
        }
    }

    private func findCharacteristic(in peripheral: CBPeripheral, service: String, characteristic: String) -> CBCharacteristic? {
        let targetService = service.lowercased()
        let targetChar = characteristic.lowercased()
        let matchingServices = (peripheral.services ?? []).filter { $0.uuid.normalized128BitUUID == targetService }
        guard matchingServices.count == 1 else { return nil }
        let matchingChars = (matchingServices[0].characteristics ?? []).filter { $0.uuid.normalized128BitUUID == targetChar }
        guard matchingChars.count == 1 else { return nil }
        return matchingChars[0]
    }
}

/// Shared CBCentralManager coordinating BLE scanning and delegating connections to Coffee & Scale drivers.
final class OpenHoyiBleCentral: NSObject, CBCentralManagerDelegate {
    private var central: CBCentralManager?
    let coffeeDriver = CoreBluetoothGattDriver(role: .coffee)
    let scaleDriver = CoreBluetoothGattDriver(role: .scale)

    private var peripheralsById: [String: CBPeripheral] = [:]
    var onBluetoothStateChanged: ((CBManagerState) -> Void)?
    var onDeviceDiscovered: ((DiscoveredBleDevice) -> Void)?
    var onScanStateChanged: ((Bool) -> Void)?

    private var scanTimer: Timer?

    override init() {
        super.init()
        coffeeDriver.peripheralResolver = { [weak self] id in self?.resolvePeripheral(id) }
        scaleDriver.peripheralResolver = { [weak self] id in self?.resolvePeripheral(id) }
    }

    /// Lazily activates CBCentralManager after the SwiftUI window has appeared, avoiding pre-scene TCC crashes.
    func activateIfNeeded() {
        guard central == nil else { return }
        let manager = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        central = manager
        coffeeDriver.central = manager
        scaleDriver.central = manager
    }

    var isPoweredOn: Bool { central?.state == .poweredOn }

    func resolvePeripheral(_ id: String) -> CBPeripheral? {
        if let cached = peripheralsById[id] { return cached }
        activateIfNeeded()
        if let uuid = UUID(uuidString: id),
           let retrieved = central?.retrievePeripherals(withIdentifiers: [uuid]).first {
            peripheralsById[id] = retrieved
            return retrieved
        }
        return nil
    }

    func startScan(duration: TimeInterval = 8.0) {
        activateIfNeeded()
        guard let central, central.state == .poweredOn else { return }
        stopScan()
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        onScanStateChanged?(true)
        scanTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            self?.stopScan()
        }
    }

    func stopScan() {
        scanTimer?.invalidate()
        scanTimer = nil
        if let central, central.isScanning {
            central.stopScan()
        }
        onScanStateChanged?(false)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        onBluetoothStateChanged?(central.state)
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let advUuids = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map(\.normalized128BitUUID) ?? []
        let hasCoffeeUuid = advUuids.contains { IosScaleClassifier.shared.isCoffeeServiceUuid(uuid128Lower: $0) }
        let uuidScaleProto = advUuids.compactMap { IosScaleClassifier.shared.protocolIdForServiceUuid(uuid128Lower: $0) }.first

        var displayName = IosScaleClassifier.shared.discoveryName(deviceName: peripheral.name, localName: localName)
        if displayName.isEmpty {
            if hasCoffeeUuid { displayName = "HOYI" }
            else if uuidScaleProto != nil { displayName = "BOOKOO Scale" }
        }
        guard !displayName.isEmpty else { return }
        let isCoffee = hasCoffeeUuid || IosScaleClassifier.shared.isCoffeeMachine(name: displayName)
        let scaleProtocol = IosScaleClassifier.shared.protocolId(name: displayName) ?? uuidScaleProto
        guard isCoffee || scaleProtocol != nil else { return }

        let id = peripheral.identifier.uuidString
        peripheralsById[id] = peripheral
        let item = DiscoveredBleDevice(
            id: id,
            name: displayName,
            rssi: RSSI.intValue,
            isCoffeeMachine: isCoffee,
            scaleProtocolId: scaleProtocol
        )
        onDeviceDiscovered?(item)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        coffeeDriver.handleDidConnect(peripheral)
        scaleDriver.handleDidConnect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        coffeeDriver.handleDidFailToConnect(peripheral, error: error)
        scaleDriver.handleDidFailToConnect(peripheral, error: error)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        coffeeDriver.handleDidDisconnect(peripheral, error: error)
        scaleDriver.handleDidDisconnect(peripheral, error: error)
    }
}
