import Foundation

/// 斑马账号体系（capi-pv.saicmotor.com）的车辆名册。
///
/// 与车控网关（app-vc.z-onesoft.com）不同，这一族用 PAT 而不是 Z-One 的 JWT，
/// 也不用 HMAC 签名：token 与 brandCode 直接进 query 或 form。
///
/// 抓包实证两个端点：
///   POST /app-mp/saicas/1.0/getModelList              form: brandCode=2&token=<PAT>
///   GET  /app-mp/vowner/1.0/findWeakAndStrongBindInfo?brandCode=2&token=<PAT>
///
/// getModelList 原始响应：
/// {
///   "req_id": "1a283749f9bea678305",
///   "data": { "msg": "请求成功", "code": 200, "data": {
///       "weakBindUserDtos": [],
///       "strongBindDtos": [{
///           "modelName": "MG07纯电-E176KW-A-610KM-26",
///           "licenseNo": "",
///           "seriesName": "MG07纯电",
///           "runType": 0,
///           "vin": "LSJEG4091TZ636559"
///       }]
///   }}
/// }
///
/// findWeakAndStrongBindInfo 额外给 marketName / seriesCode / relation。
struct VaultClient {
    let pat: String
    var brandCode: String = "2"

    private var base: URL { URL(string: "https://capi-pv.saicmotor.com/")! }

    func vehicles() async throws -> [Vehicle] {
        if let list = try? await modelList(), !list.isEmpty { return list }
        if let list = try? await bindInfo(), !list.isEmpty { return list }
        return []
    }

    // MARK: 两个端点

    private func modelList() async throws -> [Vehicle] {
        var req = URLRequest(url: base.appendingPathComponent("app-mp/saicas/1.0/getModelList"))
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=utf-8",
                     forHTTPHeaderField: "Content-Type")
        req.httpBody = Data("brandCode=\(brandCode)&token=\(pat)".utf8)
        let obj = try await send(req)
        return parse(obj, key: "strongBindDtos")
    }

    private func bindInfo() async throws -> [Vehicle] {
        var comps = URLComponents(url: base.appendingPathComponent("app-mp/vowner/1.0/findWeakAndStrongBindInfo"),
                                 resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "brandCode", value: brandCode),
                            URLQueryItem(name: "token", value: pat)]
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "GET"
        let obj = try await send(req)
        return parse(obj, key: "strongBindDtos")
    }

    // MARK: 传输与解析

    private func send(_ req: URLRequest) async throws -> Any {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        let session = URLSession(configuration: cfg)
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw APIError(code: String((resp as? HTTPURLResponse)?.statusCode ?? -1),
                           message: text)
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    /// 递归找数组：响应外面套了 req_id / data / msg / code 好几层，直接按 key 深挖。
    private func dig(_ value: Any, key: String) -> [[String: Any]]? {
        if let d = value as? [String: Any] {
            if let arr = d[key] as? [[String: Any]] { return arr }
            for v in d.values { if let r = dig(v, key: key) { return r } }
        }
        if let a = value as? [Any] {
            for v in a { if let r = dig(v, key: key) { return r } }
        }
        return nil
    }

    private func parse(_ obj: Any, key: String) -> [Vehicle] {
        guard let rows = dig(obj, key: key) else { return [] }
        return rows.compactMap { row -> Vehicle? in
            guard let vin = row["vin"] as? String, !vin.isEmpty else { return nil }
            let plate = (row["licenseNo"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (row["plateNumber"] as? String)
            let series = (row["seriesName"] as? String)
                ?? (row["marketName"] as? String)
            let model = (row["modelName"] as? String) ?? (row["marketName"] as? String)
            return Vehicle(vin: vin,
                           seriesName: series,
                           modelName: model,
                           plateNumber: plate,
                           brandCode: brandCode,
                           projectCode: row["seriesCode"] as? String,
                           isCurrent: true)
        }
    }
}