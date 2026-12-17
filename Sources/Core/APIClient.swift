import Foundation

struct APIError: LocalizedError {
    let code: String
    let message: String
    var errorDescription: String? { "\(code) \(message)" }
}

/// Z-One 网关客户端：每个请求都现场算 x-sign。
/// 关键点：sign 覆盖 METHOD 与 PATH，所以 GET 的 query 不参与签名（抓包实测一致）。
actor ZOneClient {
    private let config: AppConfig
    private let session: URLSession

    init(config: AppConfig = AppConfig()) {
        self.config = config
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        self.session = URLSession(configuration: c)
    }

    func request<T: Decodable>(_ path: String,
                               method: String = "GET",
                               query: [String: String] = [:],
                               body: [String: Any]? = nil,
                               as type: T.Type = T.self) async throws -> T {
        var comps = URLComponents(url: config.vehicleGateway.appendingPathComponent(String(path.dropFirst())),
                                  resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var req = URLRequest(url: comps.url!)
        req.httpMethod = method

        let ts = String(Int(Date().timeIntervalSince1970 * 1000))
        let nonce = ZOneSigner.nonce(timestamp: ts)
        req.allHTTPHeaderFields = ZOneSigner.headers(config.signContext, method: method,
                                                    path: path, timestamp: ts, nonce: nonce)
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw APIError(code: "-1", message: "no response")
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw APIError(code: String(http.statusCode), message: "token/sign rejected")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError(code: String(http.statusCode),
                           message: String(data: data, encoding: .utf8) ?? "")
        }
        let decoder = JSONDecoder()
        if let env = try? decoder.decode(APIEnvelope<T>.self, from: data), let v = env.data {
            return v
        }
        if let env = try? decoder.decode(APIEnvelope<T>.self, from: data),
           let code = env.code, code != "200", code != "0" {
            throw APIError(code: code, message: env.message ?? "")
        }
        return try decoder.decode(T.self, from: data)
    }

    /// 调试用：只生成请求头，不发网络。
    nonisolated func previewHeaders(path: String, method: String = "GET") -> [String: String] {
        let ts = String(Int(Date().timeIntervalSince1970 * 1000))
        let nonce = ZOneSigner.nonce(timestamp: ts)
        return ZOneSigner.headers(config.signContext, method: method, path: path,
                                  timestamp: ts, nonce: nonce)
    }

    /// 原样返回 code / message / data，用来处理 700602「执行中」这种 data 为 null 的应答。
    func rawRequest(_ path: String,
                    method: String = "GET",
                    query: [String: String] = [:],
                    body: [String: Any]? = nil) async throws -> (code: String, message: String, data: Any?) {
        var comps = URLComponents(url: config.vehicleGateway.appendingPathComponent(String(path.dropFirst())),
                                  resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var req = URLRequest(url: comps.url!)
        req.httpMethod = method
        let ts = String(Int(Date().timeIntervalSince1970 * 1000))
        let nonce = ZOneSigner.nonce(timestamp: ts)
        req.allHTTPHeaderFields = ZOneSigner.headers(config.signContext, method: method,
                                                    path: path, timestamp: ts, nonce: nonce)
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw APIError(code: "-1", message: "no response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError(code: String(http.statusCode),
                           message: String(data: data, encoding: .utf8) ?? "")
        }
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let code: String = (obj["code"] as? String)
            ?? (obj["code"] as? NSNumber).map { $0.stringValue } ?? ""
        let message = (obj["message"] as? String) ?? (obj["msg"] as? String) ?? ""
        return (code, message, obj["data"])
    }
}
