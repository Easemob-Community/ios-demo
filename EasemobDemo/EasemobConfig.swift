import Foundation

/// Demo 端公开配置（不含任何 Client ID / Client Secret）
enum EasemobConfig {
    /// 客户端公开 AppKey
    static let appKey = "easemob-demo#support-ngi"
    /// 本地 server-demo 地址（用于获取登录 Token）
    static let serverDemoBaseURL = ProcessInfo.processInfo.environment["SERVER_DEMO_URL"] ?? "http://localhost:3000"
    /// Demo 版本号
    static let demoVersion = "0.1.0"
}
