import Foundation

struct Vehicle: Codable, Identifiable, Hashable {
    var id: String { vin }
    let vin: String
    var seriesName: String?
    var modelName: String?
    var plateNumber: String?
    var brandCode: String?
    var projectCode: String?
    var isCurrent: Bool?

    enum CodingKeys: String, CodingKey {
        case vin, seriesName, modelName, plateNumber, brandCode, projectCode, isCurrent
    }
}

struct VehicleStatus: Codable {
    var vin: String?
    var lockStatus: Int?          // 0 未锁 / 1 已锁（getEntireCarInfo 返回 lockStatus）
    var batterySoc: Double?       // 剩余电量 %
    var remainingRange: Double?   // 剩余续航 km
    var chargingStatus: Int?      // 0 未充电 1 充电中 2 已充满
    var insideTemp: Double?
    var outsideTemp: Double?
    var climateOn: Bool?
    var windowsOpen: Bool?
    var trunkOpen: Bool?
    var doorsOpen: Bool?
    var updateTime: String?

    enum CodingKeys: String, CodingKey {
        case vin, lockStatus, batterySoc, remainingRange, chargingStatus
        case insideTemp, outsideTemp, climateOn, windowsOpen, trunkOpen, doorsOpen, updateTime
    }
}

enum VehicleFunction: String, Codable, CaseIterable {
    case lock
    case unlock
    case trunk
    case windowsDown
    case windowsUp
    case climateOn
    case climateOff
    case findCar
    case horn
    case seatHeating
    case steeringWheel
    case chargeStart
    case chargeStop

    /// 实测入口：POST /cvcc/controlDetail/{controlName}
    /// 表来自主二进制整张命令常量（lock / trunkLock / window / acSwitch / seek / ...）。
    var controlName: String {
        switch self {
        case .lock, .unlock:            return "lock"
        case .trunk:                    return "trunkLock"
        case .windowsDown, .windowsUp:  return "window"
        case .climateOn, .climateOff:   return "acSwitch"
        case .findCar, .horn:           return "seek"
        case .seatHeating:              return "seatHeating"
        case .steeringWheel:            return "steeringWheel"
        case .chargeStart, .chargeStop: return "charge"
        }
    }

    var submitPath: String {
        switch self {
        case .chargeStart, .chargeStop: return ZeEndpoints.charge
        default: return ZeEndpoints.control(controlName)
        }
    }

    var resultPath: String {
        switch self {
        case .chargeStart, .chargeStop: return ZeEndpoints.chargeVCResult
        default: return ZeEndpoints.vcResult
        }
    }

    /// application 载荷。除 charging 外全部来自抓包实拍（第四份 881 条，553 条 app-vc 签名全对）：
    /// 锁车 2 / 尾门 1 / 车窗 1 降 2 升 / 空调 2 开 0 关 / 寻车 1 开 0 停 /
    /// 座椅加热 level 1…3 + types [1]主驾 [2]副驾 / 方向盘加热 3 档。
    var application: [String: Any] {
        switch self {
        case .lock:        return ["vehLockSwitchState": 2]
        case .unlock:      return ["vehLockSwitchState": 1]
        case .trunk:       return ["trunkOpenStatus": 1]                       // 1 开
        case .windowsDown: return ["vehWindowSwitchState": 1]                  // 1 降
        case .windowsUp:   return ["vehWindowSwitchState": 2]                  // 2 升
        case .climateOn:   return ["rmtACSwitchState": 2, "rmtACRunningTimeReq": 10]
        case .climateOff:  return ["rmtACSwitchState": 0]                      // 关不带时长
        case .findCar:     return ["flashLightAndWhistle": 1, "duration": 10]  // 1 开
        case .horn:        return ["flashLightAndWhistle": 0, "duration": 10]  // 0 停止
        case .seatHeating: return ["seatHeatingLevel": 3, "seatHeatingTypes": [1]]
        case .steeringWheel: return ["steeringWheelHeatingStatus": 3]
        case .chargeStart: return ["chargingSwitchState": 1]
        case .chargeStop:  return ["chargingSwitchState": 2]
        }
    }
}

/// 下发应答。实测有两种：
/// `{"code":200,"data":{"eventId":…}}`（受理，可轮询）
/// `{"code":700602,"message":"执行中","data":null}`（队列里还有前一条在跑，本轮无 eventId）
struct CommandSubmission {
    var eventId: Int64? = nil
    var code: String = ""
    var message: String = ""
    var accepted: Bool { eventId != nil || code == "700602" }
}

struct CommandTicket: Codable {
    let commandId: String
    let vin: String
    var expireAt: TimeInterval?
}

// MARK: 车控结果（实证结构）

/// vcResult 里每个通道的状态块：sim / isOnline / constraint / controlResult。
struct VCStatusItem: Codable {
    var state: Int? = nil          // -1 准备执行 / 2 失败(请重试) / 其余按 message 判定
    var message: String? = nil
    var extendMessage: String? = nil
    var errorCode: Int? = nil
}

struct VCStatusBlock: Codable {
    var sim: VCStatusItem? = nil
    var isOnline: VCStatusItem? = nil
    var constraint: VCStatusItem? = nil
    var controlResult: VCStatusItem? = nil
}

/// GET /cvcc/controlDetail/vcResult?clientId=&eventId= 的 data 块。
struct VCResult: Codable {
    var channelId: Int? = nil
    var clientId: String? = nil
    var eventId: Int64? = nil
    var status: VCStatusBlock? = nil
    var result: String? = nil
    var mid: String? = nil
    var errorCode: Int? = nil
    var businessId: String? = nil

    init() {}

    var controlState: Int { status?.controlResult?.state ?? -1 }
    /// -1 还在排队；其余都是终态。
    var isFinished: Bool { controlState != -1 }
    var succeeded: Bool { controlState >= 0 && controlState != 2 }
    var messageText: String {
        status?.controlResult?.message
            ?? status?.isOnline?.message
            ?? "状态未知"
    }
    var detailText: String {
        status?.controlResult?.extendMessage ?? "-"
    }
}

struct APIEnvelope<T: Decodable>: Decodable {
    let code: String?
    let message: String?
    let data: T?

    enum CodingKeys: String, CodingKey { case code, message, data, msg }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decodeIfPresent(String.self, forKey: .code)
            ?? (try c.decodeIfPresent(Int.self, forKey: .code)).map(String.init)
        message = try c.decodeIfPresent(String.self, forKey: .message)
            ?? c.decodeIfPresent(String.self, forKey: .msg)
        data = try c.decodeIfPresent(T.self, forKey: .data)
    }

    var isSuccess: Bool { code == "0" || code == "0000" || code == "200" }
}
