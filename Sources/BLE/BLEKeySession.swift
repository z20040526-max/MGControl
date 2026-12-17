import Foundation
import CoreBluetooth

/// 数字钥匙 BLE 通道骨架。
///
/// 逆向依据：DigitalKeySdkManager（392 字节状态机，含 bleStability / rtcCalibration /
/// carAuthResultToApp / onHeartBeatDataReceived 等回调）与 ZOBLECommandProvider
/// （lock:/trunk:/alarm:/hood:/custom:operate:）。
/// 车端服务 UUID、特征值与帧格式由 SAICVehicleSDK 在配对时下发，此处按解析结果预留。
final class BLEKeySession: NSObject, ObservableObject {
    struct Frame {
        static let head: UInt8 = 0xA5
        static let tail: UInt8 = 0x5A
    }

    enum Opcode: UInt8 {
        case lock = 0x01
        case unlock = 0x02
        case trunk = 0x03
        case horn = 0x04
        case findCar = 0x05
        case climate = 0x06
        case heartbeat = 0x10
        case authResult = 0x11
        case calibration = 0x12
    }

    static let serviceUUID = CBUUID(string: "[BLE_SERVICE_UUID]")
    static let writeUUID = CBUUID(string: "[BLE_WRITE_CHAR_UUID]")
    static let notifyUUID = CBUUID(string: "[BLE_NOTIFY_CHAR_UUID]")

    @Published var state: CBManagerState = .unknown
    @Published var connected = false
    @Published var lastRSSI: Int = 0

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var sessionKey: Data?
    private var counter: UInt16 = 0

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func startScan(vin: String) {
        guard central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: [Self.serviceUUID],
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func send(_ op: Opcode, payload: Data = Data()) {
        guard let p = peripheral, let ch = writeChar else { return }
        counter &+= 1
        var frame = Data([Frame.head, op.rawValue, UInt8(counter >> 8), UInt8(counter & 0xff)])
        frame.append(payload)
        frame.append(Frame.tail)
        let plain = frame.base64EncodedString()
        let encrypted: String? = sessionKey.flatMap { keyData -> String? in
            guard let key = String(data: keyData, encoding: .utf8) else { return nil }
            return Crypto.aes128ECBEncrypt(plain, key: key)
        }
        p.writeValue(Data((encrypted ?? plain).utf8), for: ch, type: .withResponse)
    }

    func lock() { send(.lock) }
    func unlock() { send(.unlock) }
    func openTrunk() { send(.trunk) }
}

extension BLEKeySession: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) { state = central.state }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        lastRSSI = RSSI.intValue
        self.peripheral = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
        central.stopScan()
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connected = true
        peripheral.discoverServices([Self.serviceUUID])
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let svc = peripheral.services?.first(where: { $0.uuid == Self.serviceUUID }) else { return }
        peripheral.discoverCharacteristics([Self.writeUUID, Self.notifyUUID], for: svc)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for ch in service.characteristics ?? [] {
            if ch.uuid == Self.writeUUID { writeChar = ch }
            if ch.uuid == Self.notifyUUID {
                peripheral.setNotifyValue(true, for: ch)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        // 帧解析：去头尾 -> Base64/AES 解开 -> opcode 分发（心跳、鉴权结果、标定、车况）
    }
}
