import Foundation

/// AppServer 登录响应模型
struct ServerLoginResponse: Decodable {
    let username: String
    let easemobUserId: String
    let nickname: String?
    let avatarUrl: String?
    let signature: String?
    let appKey: String
    let token: String
    let expiresIn: Int
    let sessionToken: String
}

/// AppServer 续签响应模型
struct ServerTokenResponse: Decodable {
    let token: String
    let expiresIn: Int
}

/// AppServer 搜索用户响应模型
struct ServerSearchUsersResponse: Decodable {
    struct Item: Decodable {
        let userId: String
        let username: String
        let nickname: String?
        let avatarUrl: String?
    }
    let users: [Item]
}

/// Demo 层 AppServer 交互服务：负责注册、登录、Token 续签与真模糊搜索（Kit 不直接访问 AppServer）
final class ChatService: @unchecked Sendable {
    static let shared = ChatService()

    private let lock = NSLock()
    private var cachedImToken: String?
    private var sessionToken: String?

    private init() {}

    /// 注册账号（写入 server-demo SQLite）
    func register(username: String, password: String) async throws {
        guard let url = URL(string: "\(EasemobConfig.serverDemoBaseURL)/api/register") else {
            throw makeError("无效的 server-demo 地址")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["username": username, "password": password])

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let msg = parseErrorMessage(data) ?? "注册失败（HTTP \(http.statusCode)）"
            throw makeError(msg)
        }
    }

    /// 使用用户名和密码登录 server-demo，换取环信 IM Token 与 App 登录态
    func login(username: String, password: String) async throws -> ServerLoginResponse {
        guard let url = URL(string: "\(EasemobConfig.serverDemoBaseURL)/api/login") else {
            throw makeError("无效的 server-demo 地址")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["username": username, "password": password])

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let msg = parseErrorMessage(data) ?? "登录失败（HTTP \(http.statusCode)）"
            throw makeError(msg)
        }
        let decoded = try JSONDecoder().decode(ServerLoginResponse.self, from: data)
        lock.withLock {
            cachedImToken = decoded.token
            sessionToken = decoded.sessionToken
        }
        return decoded
    }

    /// 供 EMKit tokenProvider 调用：优先消费刚登录拿到的 token，过期时自动用 sessionToken 续签
    func fetchToken(userId: String) async throws -> (token: String, appKey: String) {
        let (initialToken, currentSession) = lock.withLock { () -> (String?, String?) in
            let t = cachedImToken
            cachedImToken = nil
            return (t, sessionToken)
        }
        if let token = initialToken, !token.isEmpty {
            return (token, EasemobConfig.appKey)
        }
        guard let sess = currentSession, !sess.isEmpty else {
            throw makeError("登录态已失效，请重新登录")
        }
        guard let url = URL(string: "\(EasemobConfig.serverDemoBaseURL)/api/easemob/token") else {
            throw makeError("无效的 server-demo 地址")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(sess)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw makeError("续签 Token 失败（HTTP \(http.statusCode)）")
        }
        let decoded = try JSONDecoder().decode(ServerTokenResponse.self, from: data)
        return (decoded.token, EasemobConfig.appKey)
    }

    /// 调用 server-demo 真模糊搜索已注册用户
    func searchUsers(keyword: String) async throws -> [ServerSearchUsersResponse.Item] {
        let sess = lock.withLock { sessionToken }
        guard let sess, !sess.isEmpty else { return [] }
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        guard let url = URL(string: "\(EasemobConfig.serverDemoBaseURL)/api/users/search?q=\(encoded)") else {
            return []
        }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(sess)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            return []
        }
        let decoded = try JSONDecoder().decode(ServerSearchUsersResponse.self, from: data)
        return decoded.users
    }

    private func parseErrorMessage(_ data: Data) -> String? {
        if let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = dict["error"] as? String {
            return err
        }
        return nil
    }

    private func makeError(_ message: String) -> NSError {
        NSError(domain: "EasemobDemo", code: -1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
