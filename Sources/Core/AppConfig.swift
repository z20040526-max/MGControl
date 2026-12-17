import Foundation

enum MGEnvironment: String, CaseIterable {
    case production = "PD"
    case preProduction = "PP"
    case qa = "QA"

    /// 车控/数字钥匙网关（Z-One TSP）。抓包里 63 条请求全部落在这里。
    var vehicleGateway: URL {
        switch self {
        case .production: return URL(string: "https://app-vc.z-onesoft.com/")!
        case .preProduction: return URL(string: "https://app-vc-pre-ali.z-onesoftware.com/")!
        case .qa: return URL(string: "https://app-es33.z-onesoft.com/")!
        }
    }

    /// 账号/消息网关（斑马 app-mp）。登录、车辆列表、消息在这里。
    var accountGateway: URL {
        switch self {
        case .production: return URL(string: "https://mp.ebanma.com/app-mp/")!
        case .preProduction: return URL(string: "https://mp-pp.ebanma.com:20015/app-mp/")!
        case .qa: return URL(string: "https://mp-qa.ebanma.com:20016/app-mp/")!
        }
    }

    var appKey: String {
        switch self {
        case .production, .preProduction, .qa: return "f0935eb92fb343ce822b12f7d9f32d73"
        }
    }

    /// 主二进制字符串表里的 Z-One 签名密钥；抓包 553/553 命中。
    var appSecret: String {
        switch self {
        case .production, .preProduction, .qa: return "4ab61ec39f374823af1b7e8e4517f78d"
        }
    }

    var tenantCode: String {
        switch self {
        case .production, .preProduction, .qa: return "R_Tenant"
        }
    }

    /// plist 里的 EncryptSecretKey：AES-128-ECB 业务体加密（PIN、手机号）。
    var encryptSecretKey: String {
        switch self {
        case .production: return "LID4W435Ju"
        case .preProduction: return "ayaptNpPJa"
        case .qa: return "Plc8LHZYkU"
        }
    }
}

struct AppConfig {
    // MARK: 出厂预置（来自 proxy_2026-12-17_d.har：881 条请求，553 条带 x-token，
    // 全部字段去重后各只有 1 个值，所以这四条就是唯一真值）
    //
    // 装上即用：Keychain 里已有用户改过的值就优先用 Keychain，否则直接落这套。
    // token 到期时间 2026-12-24 19:28:19 +08:00；到期后在登录页粘新 token 即可覆盖。

    static let bakedBearer = "eyJhbGciOiJIUzI1NiJ9.eyJkZXZpY2VUeXBlIjoiMiIsImNoYW5uZWwiOiJBUFAiLCJ0ZW5hbnRDb2RlIjoiUl9UZW5hbnQiLCJhY2Nlc3NUb2tlbiI6IiIsImFsbG93TXVsdGlEZXZpY2UiOmZhbHNlLCJ1c2VySWQiOiIxMzQyNjg4IiwiZGV2aWNlSWQiOiJGODAxRDY0OC1GMTY2LTRCMTgtODJGOS0zNUQ5NUY2MTg3ODYiLCJkZXZpY2VTY3JlZW4iOiIxIiwiYnJhbmQiOiJNRyIsImlhdCI6MTc5NzUwNjg5OSwiZXhwIjoxNzk4MTExNjk5fQ.fGDo4tKh7vnszXLPnnTymxXnUWI2S5TXkWsiEDbcnzs"
    static let bakedVin = "LSJEG4091TZ636559"
    static let bakedDeviceId = "F801D648-F166-4B18-82F9-35D95F618786"
    static let bakedUserId = "1342688"
    static let bakedUserName = "yzc"

    /// 斑马账号体系的 PAT（capi-pv.saicmotor.com 的车库名册用这个，不是 JWT）。
    /// 四份抓包里共出现 4 个候选，这一条是 2026-12-17 11:28 最新的。
    /// 依次备选：
    ///   d1fa68a45e3a4c2b8307e47eb56abb88-prod_SAIC   （2026-12-17 10:03）
    ///   f0db75754ce242a998a0d1392786eee4-prod_SAIC   （2026-12-17 10:03）
    ///   71713d25c9d4439f917c9a071fb414e4-prod_SAIC   （2026-12-17 11:28）
    static let bakedPAT = "33e743d05ffa4ebe9ccf5fce53512a95-prod_SAIC"
    static let bakedPATFallbacks = [
        "33e743d05ffa4ebe9ccf5fce53512a95-prod_SAIC",
        "d1fa68a45e3a4c2b8307e47eb56abb88-prod_SAIC",
        "f0db75754ce242a998a0d1392786eee4-prod_SAIC",
        "71713d25c9d4439f917c9a071fb414e4-prod_SAIC"
    ]

    var environment: MGEnvironment = .production

    var deviceId: String = KeychainStore.string(for: .deviceId) ?? AppConfig.bakedDeviceId
    var userId: String = KeychainStore.string(for: .userId) ?? AppConfig.bakedUserId
    var userName: String = AppConfig.bakedUserName
    var vehicleId: String = KeychainStore.string(for: .vin) ?? AppConfig.bakedVin

    /// x-token 是 Bearer JWT：Keychain 优先，缺省用出厂预置。
    var bearer: String? = KeychainStore.string(for: .token) ?? AppConfig.bakedBearer

    /// PAT 只在查车库名册时用（capi-pv.saicmotor.com）。
    var pat: String = KeychainStore.string(for: .pat) ?? AppConfig.bakedPAT

    var vehicleGateway: URL { environment.vehicleGateway }
    var accountGateway: URL { environment.accountGateway }

    var signContext: ZOneSigner.Context {
        ZOneSigner.Context(appKey: environment.appKey, appSecret: environment.appSecret,
                           tenantCode: environment.tenantCode, bearer: bearer,
                           userId: userId, userName: userName,
                           vehicleId: vehicleId, deviceId: deviceId)
    }
}
