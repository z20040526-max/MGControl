import Foundation

/// 路径全部来自两条线索：
/// 1. 主二进制字符串表（整张 `/cvcc/controlDetail/*` 命令表）；
/// 2. 抓包实测（app-vc.z-onesoft.com 上真实打通的路径）。
enum ZeEndpoints {
    // 车辆
    static let currentVehicle      = "/car/api/app/currentVehicle"
    static let simpleVehicleInfo   = "/car/api/app/getSimpleVehicleInfo"
    static let vehicleId           = "/ccds/app/vehicleId"
    static let mileageByVin        = "/car/mileage/getByVin"
    static let otaTask             = "/car/ota/upgrade_task_query"

    // 数字钥匙
    static let carActivationStatus = "/app/cid/secureChannel/getCarActivationStatus"
    static let nxKey               = "/app/cid/key/QueryOrCreateNxKey"
    static let calibrationGenerate = "/app/cid/calibration/personalData/generate"
    static let keyInfo             = "/ccds/app/user/keyInfo"

    // 车控权限 / 场景
    static let remoteControlTime   = "/cvcc/controSetting/getRemoteControlTimeList"
    static let sentryStatus        = "/csm/sentryMode/acquireSentryModeStatus"
    static let fullPrivilege       = "/cca/api/getFullPrivilege"
    static let unreadCount         = "/cmc/message/phone/unReadCount"

    // 车控执行（已由第二份抓包实证：POST 下发拿 eventId，GET vcResult 轮询）
    static func control(_ name: String) -> String { "/cvcc/controlDetail/" + name }
    static let vcResult            = "/cvcc/controlDetail/vcResult"
    static let remoteTimeSetting   = "/cvcc/controSetting/remoteControlTimeSetting"

    // 充电走另一套入口，结果在 /car/charge/vcResult
    static let charge              = "/car/charge/chrgng"
    static let discharge           = "/car/charge/discharge"
    static let chargeVCResult      = "/car/charge/vcResult"
    static let chargeCap           = "/car/charge/chargeCap"
    static let chargeCurrent       = "/car/charge/chargeElectricCurrent"
}

enum MpEndpoints {
    static let loginWithPAT   = "car/account/appLoginWithPAT"
    static let vehicleList    = "car/account/appVehicleList"
    static let bluetoothKeys  = "user/1.0/bluetoothAndDigitalKeys"
    static let findUserInfo   = "user/2.0/findUserInfo"
    static let registDevice    = "user/1.0/registDeviceIdV2"
    static let boundVehicles  = "user/2.0/findSimpleBoundVehicleList"
}
