import Foundation

/// AppServer 响应模型
struct ServerLoginResponse: Decodable {
    let appKey: String
    let token: String
    let expiresIn: Int
}

/// Demo 层 AppServer 交互服务：负责注册与获取环信登录 Token（Kit 不直接访问 AppServer）
final class ChatService: @unchecked Sendable {
    static let shared = ChatService()

    private init() {}

    /// 请求 server-demo 获取指定用户的环信 Token 与 AppKey
    func fetchToken(userId: String, password: String = "emkit-demo-pass") async throws -> (token: String, appKey: String) {
        let base = EasemobConfig.serverDemoBaseURL

        // 1. 幂等注册账号（若已存在则忽略）
        if let regURL = URL(string: "\(base)/api/register") {
            var regReq = URLRequest(url: regURL)
            regReq.httpMethod = "POST"
            regReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            regReq.httpBody = try JSONSerialization.data(withJSONObject: ["username": userId, "password": password])
            _ = try? await URLSession.shared.data(for: regReq)
        }

        // 2. 登录换取环信 Token
        guard let loginURL = URL(string: "\(base)/api/login") else {
            throw NSError(domain: "EasemobDemo", code: -1, userInfo: [NSLocalizedDescriptionKey: "无效的 server-demo 地址"])
        }
        var req = URLRequest(url: loginURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["username": userId, "password": password])

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "EasemobDemo", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "登录失败(\(http.statusCode)): \(body)"])
        }
        let decoded = try JSONDecoder().decode(ServerLoginResponse.self, from: data)
        return (decoded.token, decoded.appKey)
    }
}
