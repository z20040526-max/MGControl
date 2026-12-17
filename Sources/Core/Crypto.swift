import Foundation
import CryptoKit
import CommonCrypto

enum Crypto {
    static func md5Hex(_ string: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(_ string: String) -> String {
        SHA256.hash(data: Data(string.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func hmacSHA256Hex(_ string: String, key: String) -> String {
        let mac = HMAC<SHA256>.authenticationCode(for: Data(string.utf8), using: SymmetricKey(data: Data(key.utf8)))
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    /// Z-One 网关 x-sign 用的就是这一条：HMAC-SHA256 后走标准 Base64（带 = 补位）。
    static func hmacSHA256Base64(_ string: String, key: String) -> String {
        let mac = HMAC<SHA256>.authenticationCode(for: Data(string.utf8), using: SymmetricKey(data: Data(key.utf8)))
        return Data(mac).base64EncodedString()
    }

    // MARK: AES-128-ECB + PKCS7（与 VehicleAES128 / AES128Util 行为一致）
    //
    // 写法要点：容量 `outCapacity` 与输出长度 `produced` 全在闭包外取常量 / 由闭包返回，
    // 闭包内只碰指针。这样既满足 Swift 的独占访问检查（overlapping access to 'out'），
    // 也避免在不透明指针里做 Data.count 读取。

    static func aes128ECBEncrypt(_ plain: String, key: String) -> String? {
        let data = Data(plain.utf8)
        let keyData = Array(key.utf8.prefix(16))
        guard keyData.count == 16 else { return nil }

        let outCapacity = data.count + kCCBlockSizeAES128
        var out = Data(count: outCapacity)

        let (status, produced): (CCCryptorStatus, Int) = out.withUnsafeMutableBytes { outBytes in
            var length = 0
            let st: CCCryptorStatus = keyData.withUnsafeBytes { keyBytes in
                data.withUnsafeBytes { inBytes in
                    CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                            keyBytes.baseAddress, keyData.count, nil,
                            inBytes.baseAddress, data.count,
                            outBytes.baseAddress, outCapacity, &length)
                }
            }
            return (st, length)
        }

        guard status == kCCSuccess, produced > 0 else { return nil }
        return out.prefix(produced).base64EncodedString()
    }

    static func aes128ECBDecrypt(base64: String, key: String) -> String? {
        guard let data = Data(base64Encoded: base64) else { return nil }
        let keyData = Array(key.utf8.prefix(16))
        guard keyData.count == 16 else { return nil }

        let outCapacity = data.count + kCCBlockSizeAES128
        var out = Data(count: outCapacity)

        let (status, produced): (CCCryptorStatus, Int) = out.withUnsafeMutableBytes { outBytes in
            var length = 0
            let st: CCCryptorStatus = keyData.withUnsafeBytes { keyBytes in
                data.withUnsafeBytes { inBytes in
                    CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                            keyBytes.baseAddress, keyData.count, nil,
                            inBytes.baseAddress, data.count,
                            outBytes.baseAddress, outCapacity, &length)
                }
            }
            return (st, length)
        }

        guard status == kCCSuccess, produced > 0 else { return nil }
        return String(data: out.prefix(produced), encoding: .utf8)
    }
}