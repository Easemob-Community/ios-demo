import UIKit
import HyphenateChat
import EMKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        // 1. 由 Demo 层直接使用 AppKey 初始化环信 5.x SDK
        let options = EMOptions(appkey: EasemobConfig.appKey)
        options.enableConsoleLog = true
        options.autoLoadConversations = true
        EMClient.shared().initializeSDK(with: options)

        // 2. 注入 Kit 配置：Token 获取委托给 Demo 的 ChatService（请求 server-demo）
        let kitConfig = KitConfig { userId in
            try await ChatService.shared.fetchToken(userId: userId)
        }
        Kit.shared.setup(config: kitConfig)

        // 3. 监听后续期占位功能事件，按规范提示“下期见”
        Kit.shared.onEvent(EventNames.featureUnavailable) { [weak self] (payload: FeatureUnavailablePayload) in
            let alert = UIAlertController(title: "下期见", message: "功能 \(payload.feature) 暂未开放", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "知道了", style: .default))
            self?.activeTopViewController()?.present(alert, animated: true)
        }
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        // 适配 iOS 27 强制 UIScene 生命周期
        let config = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }

    private func activeTopViewController() -> UIViewController? {
        let keyWindow = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow } ?? window
        var vc = keyWindow?.rootViewController
        while let presented = vc?.presentedViewController {
            vc = presented
        }
        return vc
    }
}

/// 标准 UISceneDelegate，兼容 iOS 15 ~ iOS 27 场景生命周期
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let win = UIWindow(windowScene: windowScene)
        let loginVC = DemoLoginViewController { [weak win] in
            win?.rootViewController = EMKitTabBarController(kit: .shared)
        }
        win.rootViewController = UINavigationController(rootViewController: loginVC)
        win.makeKeyAndVisible()
        self.window = win
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        EMClient.shared().applicationDidEnterBackground(UIApplication.shared)
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        EMClient.shared().applicationWillEnterForeground(UIApplication.shared)
    }
}

// MARK: - Demo 登录页

/// Demo 登录视图控制器：输入用户名后经由 Kit.shared.login 登录并进入 EMKit 主界面
@MainActor
final class DemoLoginViewController: UIViewController {
    private let onLoggedIn: () -> Void
    private let userField = UITextField()
    private let statusLabel = UILabel()
    private let loginButton = UIButton(type: .system)

    init(onLoggedIn: @escaping () -> Void) {
        self.onLoggedIn = onLoggedIn
        super.init(nibName: nil, bundle: nil)
        self.title = "EMKit Demo \(EasemobConfig.demoVersion)"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        userField.placeholder = "输入用户 ID（默认 emkit_ios_a）"
        userField.text = "emkit_ios_a"
        userField.borderStyle = .roundedRect
        userField.autocapitalizationType = .none

        loginButton.setTitle("登录并进入 EMKit", for: .normal)
        loginButton.backgroundColor = .systemBlue
        loginButton.setTitleColor(.white, for: .normal)
        loginButton.layer.cornerRadius = 10
        loginButton.heightAnchor.constraint(equalToConstant: 46).isActive = true
        loginButton.addTarget(self, action: #selector(didTapLogin), for: .touchUpInside)

        statusLabel.font = .systemFont(ofSize: 13)
        statusLabel.textColor = .secondaryLabel
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [userField, loginButton, statusLabel])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -40),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28),
        ])
    }

    @objc private func didTapLogin() {
        let uid = userField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !uid.isEmpty else {
            statusLabel.text = "请输入用户 ID"
            return
        }
        loginButton.isEnabled = false
        statusLabel.text = "正在通过 server-demo 获取 Token 并登录..."
        Task { [weak self] in
            guard let self else { return }
            do {
                try await Kit.shared.login(userId: uid)
                self.onLoggedIn()
            } catch {
                self.loginButton.isEnabled = true
                self.statusLabel.text = "登录失败: \(error.localizedDescription)"
            }
        }
    }
}
