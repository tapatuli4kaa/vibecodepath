import Foundation
import CryptoKit

/// telepath's server (telepath.lol/api, tools/badges/telepath_badges.py): where it is, and the header that tells it a
/// request comes from the app. without the header the server answers 404 to everything, so the site gives nothing
/// away; the key is a ci secret, written into this file at build time (TELEPATH_BADGES_CLIENT_KEY in the workflow).
enum TelepathServerClient {
    static let baseUrl = "https://telepath.lol/api"

    private static let clientKeyHex = "TELEPATH_BADGES_CLIENT_KEY"

    private static let clientKey: SymmetricKey? = {
        let hex = TelepathServerClient.clientKeyHex
        guard hex.count == 64 else {
            return nil
        }
        var bytes = [UInt8]()
        bytes.reserveCapacity(32)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index ..< next], radix: 16) else {
                return nil
            }
            bytes.append(byte)
            index = next
        }
        return SymmetricKey(data: Data(bytes))
    }()

    /// a request to `path` (for example "/v1/own"), signed for the server.
    static func request(path: String, method: String, body: Data? = nil) -> URLRequest? {
        guard let url = URL(string: TelepathServerClient.baseUrl + path) else {
            return nil
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20.0)
        request.httpMethod = method
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let clientKey = TelepathServerClient.clientKey {
            let timestamp = "\(Int(Date().timeIntervalSince1970))"
            let message = Data("\(timestamp)\n\(method)\n\(path)".utf8)
            let mac = HMAC<SHA256>.authenticationCode(for: message, using: clientKey)
            let macHex = mac.map { String(format: "%02x", $0) }.joined()
            request.setValue(timestamp + "." + macHex, forHTTPHeaderField: "X-Telepath-Client")
        }
        return request
    }
}
