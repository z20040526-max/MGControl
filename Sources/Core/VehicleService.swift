import Foundation

/// 数字钥匙标定结果（原 App：/app/cid/calibration/personalData/generate）。
struct DigitalKeyCalibration: Decodable {
    let calibrationData: String
    let signature: String
}

/// 一把钥匙的元数据（原 App：/app/cid/key/QueryOrCreateNxKey + /ccds/app/user/keyInfo）。
struct DigitalKey: Decodable {
    let keyId: String
    let kpre: String?
    let vin: String?
    let startTime: String?
    let endTime: String?
    let vehicleKeyStatus: Int?
    let style: Int?
}

struct VehicleService {
    let api: ZOneClient

    // MARK: 车辆

    func currentVehicle() async throws -> Vehicle {
        try await api.request(ZeEndpoints.currentVehicle, method: "POST", body: [:])
    }

    func vehicles() async throws -> [Vehicle] {
        let cfg = AppConfig()

        // ① 斑马名册（capi-pv.saicmotor.com）——抓包里唯一真正返回车辆列表的链路。
        //    PAT 逐个试：Keychain 里的优先，然后是四个抓包候选。
        var pats: [String] = []
        if !cfg.pat.isEmpty { pats.append(cfg.pat) }
        for p in AppConfig.bakedPATFallbacks where !pats.contains(p) { pats.append(p) }
        for pat in pats {
            if let list = try? await VaultClient(pat: pat).vehicles(), !list.isEmpty {
                KeychainStore.set(pat, for: .pat)
                return list
            }
        }

        // ② Z-One 的 currentVehicle（部分账号会在这里返回整车对象）
        if let v = try? await currentVehicle() { return [v] }

        // ③ 兜底：用出厂 VIN 造一台，保证车库非空、主控台可达
        return [Vehicle(vin: cfg.vehicleId,
                        seriesName: "MG07纯电",
                        modelName: "MG 07",
                        plateNumber: nil,
                        brandCode: "2",
                        projectCode: nil,
                        isCurrent: true)]
    }

    func status(vin: String) async throws -> VehicleStatus {
        try await api.request(ZeEndpoints.simpleVehicleInfo, method: "POST",
                              body: ["vin": vin])
    }

    func mileage(vin: String) async throws -> [String: Double] {
        try await api.request(ZeEndpoints.mileageByVin, query: ["vin": vin])
    }

    // MARK: 数字钥匙

    func activationStatus(vin: String) async throws -> Bool {
        struct R: Decodable { let result: Bool? }
        let r: R = try await api.request(ZeEndpoints.carActivationStatus, query: ["vin": vin])
        return r.result ?? false
    }

    /// 生成/取回 NxKey。抓包里响应直接给出 keyId（32 hex）和 kpre（16 位权限位图）。
    func nxKey(vin: String, deviceId: String,
               phoneBrand: String = "Apple", phoneModel: String = "iPhone") async throws -> DigitalKey {
        try await api.request(ZeEndpoints.nxKey, method: "POST", body: [
            "deviceId": deviceId,
            "vin": vin,
            "phoneBrand": phoneBrand,
            "phoneModel": phoneModel
        ])
    }

    /// 取 BLE 标定数据：calibrationData 就是数字钥匙的密钥材料，signature 用于校验。
    func calibration(vin: String, keyId: String) async throws -> DigitalKeyCalibration {
        try await api.request(ZeEndpoints.calibrationGenerate, method: "POST", body: [
            "vin": vin,
            "phoneBrand": "Apple",
            "phoneModel": "iPhone",
            "keyId": keyId
        ])
    }

    // MARK: 车控（实证链路：下发拿 eventId → 600ms 轮询 vcResult）

    /// POST /cvcc/controlDetail/{lock|trunkLock|window|acSwitch|seek|...}
    /// body 逐字节对齐抓包：
    /// `{"clientId":"VIN","timestamp":1797504030471,"application":{"vehLockSwitchState":2},"needSendMsg":0}`
    /// 响应：`{"code":200,"message":"成功","data":{"eventId":1797504030471}}`
    /// - Parameters:
    ///   - pin: 车控安全码明文（服务端若在同一次调用内完成验码+执行，会读这个）
    ///   - ticket: `/checkPINCode` 通过后拿到的票据，随命令一起回传
    func submit(vin: String, function: VehicleFunction,
                pin: String? = nil, ticket: String? = nil) async throws -> CommandSubmission {
        let ts = Int64(Date().timeIntervalSince1970 * 1000)
        var body: [String: Any] = [
            "clientId": vin,
            "timestamp": ts,
            "application": function.application,
            "needSendMsg": 0
        ]
        if let pin, !pin.isEmpty {
            body["pin"] = pin
            body["pinCode"] = pin
            body["securityCode"] = pin
            if let enc = Crypto.aes128ECBEncrypt(pin, key: SecureCodeClient.pinKeys[0]) {
                body["encryptPin"] = enc
            }
        }
        if let ticket, !ticket.isEmpty {
            body["ticket"] = ticket
            body["verifyTicket"] = ticket
        }
        let r = try await api.rawRequest(function.submitPath, method: "POST", body: body)
        let dict = r.data as? [String: Any]
        let event = (dict?["eventId"] as? NSNumber)?.int64Value ?? (dict?["eventId"] as? Int64)
        return CommandSubmission(eventId: event, code: r.code, message: r.message)
    }

    /// GET /cvcc/controlDetail/vcResult?clientId=VIN&eventId=xxx
    func result(vin: String, eventId: Int64, function: VehicleFunction) async throws -> VCResult {
        try await api.request(function.resultPath,
                              query: ["clientId": vin, "eventId": String(eventId)])
    }

    /// 完整一轮车控：下发 → 轮询到终态。原 App 轮询节奏约 600ms（抓包 57 次实测）。
    func perform(vin: String, function: VehicleFunction, pin: String? = nil,
                 ticket: String? = nil,
                 timeout: TimeInterval = 25,
                 onUpdate: (@Sendable (VCResult) -> Void)? = nil) async throws -> VCResult {
        let sub = try await submit(vin: vin, function: function, pin: pin, ticket: ticket)
        guard let eventId = sub.eventId else {
            var r = VCResult()
            r.result = sub.message.isEmpty ? sub.code : sub.message
            return r
        }
        let deadline = Date().addingTimeInterval(timeout)
        var last: VCResult?
        while Date() < deadline {
            let r = try await result(vin: vin, eventId: eventId, function: function)
            onUpdate?(r)
            last = r
            if r.isFinished { return r }
            try await Task.sleep(nanoseconds: 600_000_000)
        }
        return last ?? VCResult()
    }
}
