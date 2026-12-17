import Foundation

struct LoginResult {
    let token: String            // 裸 JWT，不含 "Bearer "
    let userId: String?
    let deviceId: String?
    let raw: [String: Any]
    var pat: String? = nil       // 同一回应里若夹带 PAT，一并留存给车库名册用
    var bearer: String { "Bearer " + token }
}

/// Z-One 账号体系（app-vc.z-onesoft.com）的登录 / 续期 / 退出。
///
/// 端点全部来自主二进制字符串表，与车控同网关、同一套 HMAC-SHA256 签名：
///   POST /cca/api/smsCode             发短信验证码
///   POST /cca/api/smsCodeVerify       校验验证码 → 出 token（或出 PAT）
///   POST /car/account/appLoginWithPAT 用 PAT 换 Z-One 的 x-token（JWT）
///   POST /car/account/appRefreshToken JWT 续期
///   POST /car/account/appLogout       退出
///
/// 报文形态按抓包实证分两族：
///   /cca/api/*        → 裸字段平铺   {"vin":..,"needParams":true}
///   /car/account/*    → 平铺 + application 双层封装
///
/// 「140101 业务类型不能为空」的根因证据：字符串表里登录方法签名是
///   afLoginWithServiceType:ClientId:
/// 即业务类型字段名 = serviceType，配对字段 = clientId。serviceType 取值
/// 在二进制里没有硬编码常量，所以按 MG → 2 → 1 → app → car 顺序轮试，
/// 命中一次就记进 UserDefaults，后续固定用那一个。
actor AccountService {
    private let gateway: URL
    private let session: URLSession
    private let config: AppConfig

    static let serviceTypes = ["MG", "2", "1", "app", "car", "vehicle"]
    private static let serviceTypeKey = "mg.serviceType"

    init(config: AppConfig = AppConfig()) {
        self.config = config
        self.gateway = config.vehicleGateway
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 25
        c.timeoutIntervalForResource = 40
        self.session = URLSession(configuration: c)
    }

    // MARK: - 业务类型候选顺序

    private var orderedServiceTypes: [String] {
        let cached = UserDefaults.standard.string(forKey: Self.serviceTypeKey)
        var list = Self.serviceTypes
        if let cached, let i = list.firstIndex(of: cached) {
            list.remove(at: i)
            list.insert(cached, at: 0)
        }
        return list
    }

    private func remember(serviceType: String) {
        UserDefaults.standard.set(serviceType, forKey: Self.serviceTypeKey)
    }

    /// cca 族的公共必填字段：业务类型 + 客户ID（clientId 在车控链路里就是 VIN）
    private func base(serviceType: String) -> [String: Any] {
        [
            "serviceType": serviceType,
            "getServiceType": serviceType,
            "bizType": serviceType,
            "businessType": serviceType,
            "clientId": config.vehicleId,
            "vin": config.vehicleId,
            "brandCode": "2",
            "brandcode": "MG",
            "appId": "MG",
            "deviceId": config.deviceId,
            "deviceid": config.deviceId,
            "areaCode": "86",
            "countryCode": "86",
            "countrycode": "86"
        ]
    }

    // MARK: - 发短信

    @discardableResult
    func sendSms(mobile: String) async throws -> [String: Any] {
        var lastError: Error = APIError(code: "-1", message: "smsCode 全部候选未通")
        for st in orderedServiceTypes {
            var body = base(serviceType: st)
            body["mobile"] = mobile
            body["phone"] = mobile
            body["userName"] = mobile
            body["type"] = "1"
            body["smsType"] = "1"
            body["loginType"] = 1
            do {
                let obj = try await post("/cca/api/smsCode", application: body)
                remember(serviceType: st)
                return obj
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    // MARK: - 短信验证码登录

    func login(mobile: String, smsCode: String) async throws -> LoginResult {
        var lastError: Error = APIError(code: "-1", message: "smsCodeVerify 全部候选未通")
        for st in orderedServiceTypes {
            var body = base(serviceType: st)
            body["mobile"] = mobile
            body["phone"] = mobile
            body["userName"] = mobile
            body["smsCode"] = smsCode
            body["verificationCode"] = smsCode
            body["code"] = smsCode
            body["loginType"] = 1
            body["type"] = "1"
            do {
                let obj = try await post("/cca/api/smsCodeVerify", application: body)
                remember(serviceType: st)
                if let jwt = Self.findJWT(in: obj) { return Self.makeResult(jwt, obj) }
                if let pat = Self.findPAT(in: obj) { return try await loginWithPAT(pat) }
                lastError = APIError(code: "200", message: "回应里没有找到 token")
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    // MARK: - 密码登录

    func loginWithPassword(mobile: String, password: String) async throws -> LoginResult {
        var lastError: Error = APIError(code: "-1", message: "密码登录全部候选未通")
        for st in orderedServiceTypes {
            var body = base(serviceType: st)
            body["mobile"] = mobile
            body["phone"] = mobile
            body["userName"] = mobile
            body["username"] = mobile
            body["password"] = password
            body["Password"] = password
            body["loginType"] = 2
            body["type"] = "2"
            do {
                let obj = try await post("/cca/api/smsCodeVerify", application: body)
                remember(serviceType: st)
                if let jwt = Self.findJWT(in: obj) { return Self.makeResult(jwt, obj) }
                if let pat = Self.findPAT(in: obj) { return try await loginWithPAT(pat) }
                lastError = APIError(code: "200", message: "回应里没有找到 token")
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    // MARK: - PAT 换 JWT

    func loginWithPAT(_ pat: String) async throws -> LoginResult {
        var lastError: Error = APIError(code: "-1", message: "appLoginWithPAT 全部候选未通")
        for st in orderedServiceTypes {
            var body = base(serviceType: st)
            body["pat"] = pat
            body["token"] = pat
            body["PAT"] = pat
            body["loginType"] = 2
            do {
                let obj = try await post("/car/account/appLoginWithPAT", application: body)
                remember(serviceType: st)
                if let jwt = Self.findJWT(in: obj) { return Self.makeResult(jwt, obj) }
                lastError = APIError(code: "200", message: "PAT 换 token 的回应里没有 JWT")
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    // MARK: - 续期

    func refresh(bearer: String) async throws -> LoginResult {
        var lastError: Error = APIError(code: "-1", message: "appRefreshToken 全部候选未通")
        for st in orderedServiceTypes {
            var body = base(serviceType: st)
            body["token"] = bearer
            body["refreshToken"] = bearer
            body["x-token"] = bearer
            do {
                let obj = try await post("/car/account/appRefreshToken", application: body)
                remember(serviceType: st)
                if let jwt = Self.findJWT(in: obj) { return Self.makeResult(jwt, obj) }
                lastError = APIError(code: "200", message: "续期回应里没有 JWT")
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    // MARK: - 退出

    func logout(bearer: String?) async {
        var signContext = config.signContext
        signContext.bearer = bearer
        var body = base(serviceType: orderedServiceTypes.first ?? "MG")
        body["token"] = bearer ?? ""
        body["loginType"] = 0
        _ = try? await post("/car/account/appLogout", application: body, context: signContext)
    }

    // MARK: - 传输

    private func post(_ path: String,
                      application: [String: Any],
                      context: ZOneSigner.Context? = nil) async throws -> [String: Any] {
        let ctx = context ?? config.signContext
        let comps = URLComponents(url: gateway.appendingPathComponent(String(path.dropFirst())),
                                 resolvingAgainstBaseURL: false)!
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "POST"

        let ts = String(Int(Date().timeIntervalSince1970 * 1000))
        let nonce = ZOneSigner.nonce(timestamp: ts)
        req.allHTTPHeaderFields = ZOneSigner.headers(ctx, method: "POST", path: path,
                                                    timestamp: ts, nonce: nonce)

        var body: [String: Any] = application
        if path.hasPrefix("/car/") {
            // account 族：平铺 + 双层封装
            body["timestamp"] = Int(Date().timeIntervalSince1970 * 1000)
            body["application"] = application
        } else {
            // cca 族：裸字段平铺（抓包实测 /cca/api/getFullPrivilege 就是这个形态）
            body["timestamp"] = Int(Date().timeIntervalSince1970 * 1000)
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw APIError(code: "-1", message: "no response")
        }
        let text = String(data: data, encoding: .utf8) ?? ""
        guard (200..<300).contains(http.statusCode) else {
            throw APIError(code: String(http.statusCode), message: text)
        }
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let code = (obj["code"] as? String)
            ?? (obj["code"] as? NSNumber).map { $0.stringValue } ?? ""
        if !code.isEmpty, code != "200", code != "0" {
            let msg = (obj["message"] as? String) ?? (obj["msg"] as? String) ?? text
            throw APIError(code: code, message: msg)
        }
        return obj
    }

    // MARK: - 提取

    private static func makeResult(_ jwt: String, _ raw: [String: Any]) -> LoginResult {
        let claims = jwtClaims(jwt)
        return LoginResult(token: jwt,
                           userId: claims?["userId"] as? String,
                           deviceId: claims?["deviceId"] as? String,
                           raw: raw,
                           pat: findPAT(in: raw))
    }

    static func findJWT(in value: Any) -> String? {
        if let s = value as? String { return isJWT(s) ? s : nil }
        if let d = value as? [String: Any] { return d.values.compactMap { findJWT(in: $0) }.first }
        if let a = value as? [Any] { return a.compactMap { findJWT(in: $0) }.first }
        return nil
    }

    static func findPAT(in value: Any) -> String? {
        if let s = value as? String {
            let t = s.hasPrefix("Bearer ") ? String(s.dropFirst(7)) : s
            if t.hasSuffix("-prod_SAIC") || t.hasSuffix("_SAIC") { return t }
            return nil
        }
        if let d = value as? [String: Any] { return d.values.compactMap { findPAT(in: $0) }.first }
        if let a = value as? [Any] { return a.compactMap { findPAT(in: $0) }.first }
        return nil
    }

    static func isJWT(_ s: String) -> Bool {
        let parts = s.split(separator: ".")
        guard parts.count == 3, s.hasPrefix("eyJ") else { return false }
        return jwtClaims(s) != nil
    }

    static func jwtClaims(_ jwt: String) -> [String: Any]? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return nil }
        return obj
    }

    static func expiry(_ jwt: String) -> Date? {
        guard let claims = jwtClaims(jwt), let exp = claims["exp"] as? NSNumber else { return nil }
        return Date(timeIntervalSince1970: exp.doubleValue)
    }
}
