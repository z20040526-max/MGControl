import Foundation

/// 车控安全码（Secure Code / PIN Code）校验。
///
/// 二进制实证（MGProject_PD 字符串表）：
///   user/1.2/checkPINCode            POST 校验（当前版本走这条）
///   user/1.1/checkPINCode            同一区紧邻格式化串 "pin:%@" → 字段名就是 pin
///   user/1.0/checkPINCode
///   app-mp/user/1.0/getPinStatus     查是否已设置 + 校验开关状态
///   app-mp/user/1.0/setPinStatus
///   app-mp/user/1.0/setPinStatusWithCheck
///   user/6.0/setPINCode / user/5.0/setPINCode   设置/修改
///   CfmdVK7lvJGUYgGu                 16 字符 = AES-128 密钥，PIN 上送用它加密
///   VehicleAuthSwichStatusDeviceIDKey%@_%@"     本地开关键 = VIN_设备ID
///   verifyPinCodeCommandType:params:successBlock:failBlock:   验码与命令同发
///   commandVerifyPinCodeService     校验后执行命令的服务
///   onlyVerifyPinCodeService        仅校验，不执行
///   checkPinError:checkPinErrorCode: 连错上报（errorCount 有上限）
///
/// 网关与车库名册同源：capi-pv.saicmotor.com，PAT 直连，无 HMAC 签名。
struct SecureCodeClient {
    let pat: String
    var brandCode: String = "2"

    private var base: URL { URL(string: "https://capi-pv.saicmotor.com/")! }

    struct Outcome {
        var ok: Bool = false
        var ticket: String? = nil
        var message: String = ""
        var raw: [String: Any] = [:]
    }

    /// 两个 16 字符 AES-128 密钥候选：SECURE_CODE 专用 + 全局 encryptSecretKey。
    static let pinKeys = ["CfmdVK7lvJGUYgGu", "LID4W435Ju"]

    // MARK: - 查状态

    /// 是否设过安全码、开关是否开启、剩余尝试次数。
    func status(vin: String) async -> [String: Any] {
        var fields = ["brandCode": brandCode, "token": pat, "vin": vin]
        let paths = ["app-mp/user/1.0/getPinStatus", "app-mp/user/1.1/getPinStatus"]
        for path in paths {
            if let obj = try? await post(path, fields: fields) as? [String: Any] { return obj }
            fields["clientId"] = vin
        }
        return [:]
    }

    // MARK: - 校验

    /// 校验 6 位安全码。顺序刻意收紧：先用最新路径 + 明文，再用 AES 密文，
    /// 只在「参数形态类」错误时才换路径，避免把错误次数耗在无效组合上。
    func verify(pin: String, vin: String,
                commandType: String? = nil,
                params: [String: Any]? = nil) async -> Outcome {
        var out = Outcome()
        let ciphers: [(String, String)] = [
            ("plain", pin),
            ("aes", SecureCodeClient.pinKeys.compactMap {
                Crypto.aes128ECBEncrypt(pin, key: $0)
            }.first ?? pin)
        ]
        for path in ["user/1.2/checkPINCode", "user/1.1/checkPINCode", "user/1.0/checkPINCode"] {
            for (kind, value) in ciphers {
                var fields: [String: Any] = [
                    "brandCode": brandCode,
                    "token": pat,
                    "vin": vin,
                    "clientId": vin
                ]
                fields["pin"] = value
                fields["pinCode"] = value
                if kind == "aes" { fields["encryptPin"] = value }
                if let commandType {
                    fields["commandType"] = commandType
                    fields["type"] = commandType
                }
                if let params, let d = try? JSONSerialization.data(withJSONObject: params),
                   let s = String(data: d, encoding: .utf8) {
                    fields["params"] = s
                }
                guard let obj = try? await post(path, fields: fields) as? [String: Any] else { continue }
                out.raw = obj

                if let ok = Self.digBool(obj, key: "checkResult"), ok {
                    out.ok = true
                } else if let ok = Self.digBool(obj, key: "success"), ok {
                    out.ok = true
                } else if Self.digString(obj, key: "ticket") != nil {
                    out.ok = true
                } else {
                    let code = Self.digString(obj, key: "code") ?? ""
                    if code == "200" || code == "0" || code.isEmpty { out.ok = true }
                }

                if out.ok {
                    out.ticket = Self.digString(obj, key: "ticket")
                        ?? Self.digString(obj, key: "verifyTicket")
                        ?? Self.digString(obj, key: "checkTicket")
                    out.message = "已通过"
                    return out
                }

                let msg = Self.digString(obj, key: "message")
                    ?? Self.digString(obj, key: "msg") ?? ""
                out.message = msg.isEmpty ? "安全码校验未通过" : msg

                // 码错 / 次数耗尽 —— 立刻停手，换组合只会把剩余次数烧光
                let code = Self.digString(obj, key: "code") ?? ""
                let isParamShapeError = code.hasPrefix("1401")
                    || msg.contains("业务类型")
                    || msg.contains("参数")
                if !isParamShapeError { return out }
                _ = kind
            }
        }
        return out
    }

    // MARK: - 传输

    private func post(_ path: String, fields: [String: Any]) async throws -> Any {
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=utf-8",
                     forHTTPHeaderField: "Content-Type")
        let pairs = fields.map { k, v -> String in
            let s = "\(v)".addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "\(v)"
            return "\(k)=\(s)"
        }
        req.httpBody = Data(pairs.joined(separator: "&").utf8)
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        let (data, resp) = try await URLSession(configuration: cfg).data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw APIError(code: String((resp as? HTTPURLResponse)?.statusCode ?? -1),
                           message: String(data: data, encoding: .utf8) ?? "")
        }
        return (try? JSONSerialization.jsonObject(with: data)) ?? [:]
    }

    // MARK: - 递归取值

    static func digBool(_ value: Any, key: String) -> Bool? {
        if let d = value as? [String: Any] {
            if let v = d[key] as? Bool { return v }
            if let v = d[key] as? NSNumber { return v.boolValue }
            if let v = d[key] as? String { return v == "true" || v == "1" }
            for v in d.values { if let r = digBool(v, key: key) { return r } }
        }
        if let a = value as? [Any] {
            for v in a { if let r = digBool(v, key: key) { return r } }
        }
        return nil
    }

    static func digString(_ value: Any, key: String) -> String? {
        if let d = value as? [String: Any] {
            if let v = d[key] as? String, !v.isEmpty { return v }
            if let v = d[key] as? NSNumber { return v.stringValue }
            for v in d.values { if let r = digString(v, key: key) { return r } }
        }
        if let a = value as? [Any] {
            for v in a { if let r = digString(v, key: key) { return r } }
        }
        return nil
    }
}