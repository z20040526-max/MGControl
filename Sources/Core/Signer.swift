import Foundation

/// 已用抓包全量验证：63/63 条 app-vc.z-onesoft.com 请求签名一致，0 条不符。
///
/// 原始报文（一条真实的 /csm/rtc/acquireCalledList）：
///   x-nonce      = 1797501792779SSVhKxWgageXEXEdbBQ2   （时间戳 + 16 位随机字母数字）
///   x-timestamp  = 1797501792779
///   METHOD       = POST
///   PATH         = /csm/rtc/acquireCalledList
///   x-appkey     = f0935eb92fb343ce822b12f7d9f32d73
///
/// 签名原文按换行拼接：
///   nonce \n timestamp \n METHOD \n PATH \n appKey
/// 算法：
///   x-sign = Base64( HMAC-SHA256( key = appSecret, msg = 上面那段 ) )
///
/// appSecret 常量来自主二进制字符串表：4ab61ec39f374823af1b7e8e4517f78d
enum ZOneSigner {
    static let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")

    static func nonce(timestamp: String) -> String {
        timestamp + String((0..<16).map { _ in alphabet.randomElement()! })
    }

    static func signString(method: String, path: String, timestamp: String,
                           nonce: String, appKey: String) -> String {
        [nonce, timestamp, method.uppercased(), path, appKey].joined(separator: "\n")
    }

    static func sign(method: String, path: String, timestamp: String,
                     nonce: String, appKey: String, appSecret: String) -> String {
        Crypto.hmacSHA256Base64(signString(method: method, path: path, timestamp: timestamp,
                                           nonce: nonce, appKey: appKey), key: appSecret)
    }

    struct Context {
        var appKey: String
        var appSecret: String
        var tenantCode: String
        var bearer: String?
        var userId: String?
        var userName: String?
        var vehicleId: String?
        var deviceId: String
    }

    /// 完整复刻抓包里出现的头部集合；服务端实际校验的是 x-appkey/x-nonce/x-timestamp/x-sign/x-token 这五个。
    static func headers(_ c: Context, method: String, path: String, timestamp: String,
                        nonce: String) -> [String: String] {
        var h: [String: String] = [
            "x-appkey": c.appKey,
            "x-nonce": nonce,
            "x-timestamp": timestamp,
            "x-sign": sign(method: method, path: path, timestamp: timestamp,
                           nonce: nonce, appKey: c.appKey, appSecret: c.appSecret),
            "tenantcode": c.tenantCode,
            "t-tenantcode": c.tenantCode,
            "t-channel": "APP",
            "t-platform": "iOS",
            "t-devicetype": "2",
            "t-deviceid": c.deviceId,
            "t-bmdeviceid": c.deviceId,
            "t-devicescreen": "1",
            "t-devicename": "iPhone",
            "t-deviceversion": ProcessInfo.processInfo.operatingSystemVersionString,
            "t-name": "R_Tag",
            "t-usertype": "2",
            "t-vehicletype": "1",
            "x-v": "4.0.0",
            "x-source": "app",
            "sdk-version-name": "1.0.0",
            "sdk-version-code": "1.0.0",
            "os-version": "111",
            "User-Agent": "MGProject_PD/2.3.1 (iPhone; iOS 17.0; Scale/3.00)",
            "Accept": "*/*",
            "Accept-Language": "zh-Hans-CN;q=1"
        ]
        if let b = c.bearer { h["x-token"] = b.hasPrefix("Bearer ") ? b : "Bearer \(b)" }
        if let u = c.userId { h["t-userid"] = u }
        if let n = c.userName { h["t-username"] = n }
        if let v = c.vehicleId { h["vin"] = v }
        return h
    }
}

/// mp.ebanma.com（斑马 app-mp）那一套 sign 头仍是 YTK 的 salt 方案，
/// 抓包里它只服务账号/消息类接口，跟车控无关，保留结构供后续对齐。
enum LegacySigner {
    static let salt = "edafw2436ef8a3t4"

    static func signString(appId: String, timestamp: String, nonce: String) -> String {
        "\(appId)\(timestamp)\(salt)\(nonce)"
    }

    static func sign(appId: String, timestamp: String, nonce: String, secret: String) -> String {
        Crypto.md5Hex(signString(appId: appId, timestamp: timestamp, nonce: nonce) + secret)
    }
}
