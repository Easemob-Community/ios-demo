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

/// Demo 登录视图控制器：支持输入用户名与密码通过 server-demo 注册或登录，随后进入 EMKit 主界面
@MainActor
final class DemoLoginViewController: UIViewController {
    private let onLoggedIn: () -> Void
    private let titleLabel = UILabel()
    private let subLabel = UILabel()
    private let userField = UITextField()
    private let passField = UITextField()
    private let loginButton = UIButton(type: .system)
    private let registerButton = UIButton(type: .system)
    private let statusLabel = UILabel()

    init(onLoggedIn: @escaping () -> Void) {
        self.onLoggedIn = onLoggedIn
        super.init(nibName: nil, bundle: nil)
        self.title = "EMKit Demo"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let brandColor = UIColor(red: 14 / 255.0, green: 138 / 255.0, blue: 120 / 255.0, alpha: 1)

        titleLabel.text = "环信 UIKit 5.x"
        titleLabel.font = .boldSystemFont(ofSize: 26)
        titleLabel.textAlignment = .center

        subLabel.text = "通过 server-demo 注册或登录（可与 Web Demo 互通）"
        subLabel.font = .systemFont(ofSize: 13)
        subLabel.textColor = .secondaryLabel
        subLabel.textAlignment = .center
        subLabel.numberOfLines = 0

        userField.placeholder = "用户名（如 e2e_web_a）"
        userField.borderStyle = .roundedRect
        userField.autocapitalizationType = .none
        userField.autocorrectionType = .no
        userField.heightAnchor.constraint(equalToConstant: 44).isActive = true

        passField.placeholder = "密码（至少 6 位）"
        passField.borderStyle = .roundedRect
        passField.isSecureTextEntry = true
        passField.autocapitalizationType = .none
        passField.autocorrectionType = .no
        passField.heightAnchor.constraint(equalToConstant: 44).isActive = true

        loginButton.setTitle("登录", for: .normal)
        loginButton.backgroundColor = brandColor
        loginButton.setTitleColor(.white, for: .normal)
        loginButton.titleLabel?.font = .boldSystemFont(ofSize: 16)
        loginButton.layer.cornerRadius = 10
        loginButton.heightAnchor.constraint(equalToConstant: 46).isActive = true
        loginButton.addTarget(self, action: #selector(didTapLogin), for: .touchUpInside)

        registerButton.setTitle("注册账号", for: .normal)
        registerButton.backgroundColor = UIColor(red: 237 / 255.0, green: 243 / 255.0, blue: 241 / 255.0, alpha: 1)
        registerButton.setTitleColor(brandColor, for: .normal)
        registerButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        registerButton.layer.cornerRadius = 10
        registerButton.heightAnchor.constraint(equalToConstant: 44).isActive = true
        registerButton.addTarget(self, action: #selector(didTapRegister), for: .touchUpInside)

        statusLabel.font = .systemFont(ofSize: 13)
        statusLabel.textColor = .secondaryLabel
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [
            titleLabel, subLabel, userField, passField, loginButton, registerButton, statusLabel
        ])
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -30),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28),
        ])
    }

    @objc private func didTapRegister() {
        let uid = userField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pwd = passField.text ?? ""
        guard !uid.isEmpty, pwd.count >= 6 else {
            statusLabel.text = "请输入用户名和至少 6 位密码"
            return
        }
        setBusy(true, text: "正在注册账号...")
        Task { [weak self] in
            guard let self else { return }
            do {
                try await ChatService.shared.register(username: uid, password: pwd)
                self.setBusy(false, text: "注册成功！请点击「登录」")
            } catch {
                self.setBusy(false, text: "注册失败: \(error.localizedDescription)")
            }
        }
    }

    @objc private func didTapLogin() {
        let uid = userField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pwd = passField.text ?? ""
        guard !uid.isEmpty, !pwd.isEmpty else {
            statusLabel.text = "请输入用户名和密码"
            return
        }
        setBusy(true, text: "正在通过 server-demo 登录并获取 Token...")
        Task { [weak self] in
            guard let self else { return }
            do {
                let res = try await ChatService.shared.login(username: uid, password: pwd)
                try await Kit.shared.login(userId: res.easemobUserId)
                self.onLoggedIn()
            } catch {
                self.setBusy(false, text: "登录失败: \(error.localizedDescription)")
            }
        }
    }

    private func setBusy(_ busy: Bool, text: String) {
        loginButton.isEnabled = !busy
        registerButton.isEnabled = !busy
        statusLabel.text = text
    }
}
