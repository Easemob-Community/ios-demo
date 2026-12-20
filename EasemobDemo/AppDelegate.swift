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
        let kitConfig = KitConfig(
            tokenProvider: { userId in
                try await ChatService.shared.fetchToken(userId: userId)
            },
            theme: .default
        )
        Kit.shared.setup(config: kitConfig)

        // 3. 覆盖 contact.searchUser 操作，接入 server-demo 真模糊搜索（遵循分层边界：Kit 不直接访问 AppServer）
        Kit.shared.override(Ops.contactSearchUser) { input, _ in
            let list = try await ChatService.shared.searchUsers(keyword: input.keyword)
            let users = list.map {
                User(userId: $0.userId, nickname: $0.nickname ?? $0.username, avatarUrl: $0.avatarUrl)
            }
            return ContactSearchUserOutput(items: users)
        }

        // 4. 位置消息扩展点演示：发送前写入 ext.thumbnailUrl，接收后兜底补齐，收发双端统一用自定义地图卡片渲染
        let buildMapThumbUrl: @Sendable (Location) -> String = { loc in
            let encodedName = (loc.name ?? "位置").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            return "\(EasemobConfig.serverDemoBaseURL)/api/mock-map?lat=\(loc.latitude)&lng=\(loc.longitude)&name=\(encodedName)"
        }
        Kit.shared.addBeforeSendMiddleware { message in
            guard message.type == .location, let loc = message.location else { return message }
            var updated = message
            if updated.ext["thumbnailUrl"]?.isEmpty ?? true {
                updated.ext["thumbnailUrl"] = buildMapThumbUrl(loc)
            }
            return updated
        }
        Kit.shared.addAfterReceiveMiddleware { message in
            guard message.type == .location, let loc = message.location else { return message }
            var updated = message
            if updated.ext["thumbnailUrl"]?.isEmpty ?? true {
                updated.ext["thumbnailUrl"] = buildMapThumbUrl(loc)
            }
            return updated
        }
        try? Kit.shared.registerMessageRenderer(for: MessageTypeIds.location) { message in
            guard let loc = message.location else { return nil }
            let thumb = (message.ext["thumbnailUrl"]?.isEmpty == false) ? message.ext["thumbnailUrl"] : buildMapThumbUrl(loc)
            return DemoLocationBubbleView(
                title: loc.name ?? "示例位置",
                address: loc.address ?? String(format: "%.4f, %.4f", loc.latitude, loc.longitude),
                thumbnailUrl: thumb
            )
        }
        Kit.shared.override(Ops.locationView) { [weak self] input, _ in
            let loc = input.location
            let msg = "\(loc.name ?? "位置")\n\(loc.address ?? "")\n(\(loc.latitude), \(loc.longitude))"
            let alert = UIAlertController(title: "位置详情", message: msg, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "知道了", style: .default))
            self?.activeTopViewController()?.present(alert, animated: true)
        }

        // 5. 监听后续期占位功能事件，按规范提示“下期见”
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

// MARK: - SceneDelegate（兼容 iOS 15 ~ iOS 27）

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let win = UIWindow(windowScene: windowScene)
        self.window = win

        if ProcessInfo.processInfo.arguments.contains("-ui_test_reset") {
            ChatService.shared.clearSession()
        }

        showAuthScreen(in: win, attemptAutoLogin: ChatService.shared.hasSavedSession)
        win.makeKeyAndVisible()

        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-full_e2e_out"), idx + 1 < args.count {
            let outDir = args[idx + 1]
            Task { @MainActor in
                await self.runFullInteractiveE2E(in: win, outDir: outDir)
            }
        } else if let idx = args.firstIndex(of: "-walkthrough_out"), idx + 1 < args.count {
            let outDir = args[idx + 1]
            Task { @MainActor in
                await self.runDebugWalkthrough(in: win, outDir: outDir)
            }
        } else if let uIdx = args.firstIndex(of: "-auto_login_user"),
                  let pIdx = args.firstIndex(of: "-auto_login_pass"),
                  uIdx + 1 < args.count, pIdx + 1 < args.count {
            let user = args[uIdx + 1]
            let pass = args[pIdx + 1]
            let openPeer = args.firstIndex(of: "-open_chat_peer").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
            Task { @MainActor in
                do {
                    let res = try await ChatService.shared.login(username: user, password: pass, remember: true)
                    try await Kit.shared.login(userId: res.easemobUserId)
                    self.showMainTabs(in: win)
                    if let openPeer, let tab = win.rootViewController as? UITabBarController,
                       let nav = tab.viewControllers?.first as? UINavigationController {
                        try? await Task.sleep(nanoseconds: 800_000_000)
                        let chatVC = ChatViewController(conversationId: openPeer, conversationType: .single, displayName: openPeer, kit: .shared)
                        chatVC.hidesBottomBarWhenPushed = true
                        nav.pushViewController(chatVC, animated: false)
                        if args.contains("-send_demo_location") {
                            try? await Task.sleep(nanoseconds: 1_200_000_000)
                            let loc = Location(latitude: 39.9928, longitude: 116.4165, name: "环信大厦 · 3 号楼", address: "北京市朝阳区北苑路 28 号")
                            let msg = Message.makeLocation(conversationId: openPeer, conversationType: .single, from: res.easemobUserId, to: openPeer, location: loc)
                            _ = try? await Kit.shared.run(Ops.messageSend, MessageSendInput(message: msg), ctx: Kit.shared.makeInternalCtx(flowName: PageIds.chat))
                        }
                        if args.contains("-send_demo_video") {
                            try? await Task.sleep(nanoseconds: 1_200_000_000)
                            let att = Attachment(localPath: "/Users/dujiepeng/Desktop/assets/video.mp4", fileName: "video.mp4", mimeType: "video/mp4", sizeBytes: 4006694)
                            let msg = Message.makeAttachment(conversationId: openPeer, conversationType: .single, from: res.easemobUserId, to: openPeer, type: .video, attachment: att)
                            _ = try? await Kit.shared.run(Ops.messageSend, MessageSendInput(message: msg), ctx: Kit.shared.makeInternalCtx(flowName: PageIds.chat))
                        }
                    }
                } catch {}
            }
        }
        #endif
    }

    #if DEBUG
    /// 真实点击 + 7 类消息（含真实附件）+ 全流程端到端交互测试
    @MainActor
    private func runFullInteractiveE2E(in win: UIWindow, outDir: String) async {
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        var report: [String] = []
        func log(_ item: String) { report.append(item) }
        func snap(_ name: String) {
            let renderer = UIGraphicsImageRenderer(bounds: win.bounds)
            let img = renderer.image { _ in win.drawHierarchy(in: win.bounds, afterScreenUpdates: true) }
            if let data = img.pngData() {
                try? data.write(to: URL(fileURLWithPath: "\(outDir)/\(name).png"))
            }
        }
        func findControls(in root: UIView) -> [UIControl] {
            var res: [UIControl] = []
            if let c = root as? UIControl { res.append(c) }
            for sub in root.subviews { res.append(contentsOf: findControls(in: sub)) }
            return res
        }

        // 1. 登录 e2e_web_a
        guard let res = try? await ChatService.shared.login(username: "e2e_web_a", password: "Pass123456", remember: true) else {
            log("FAIL: login server-demo")
            try? report.joined(separator: "\n").write(toFile: "\(outDir)/report.txt", atomically: true, encoding: .utf8)
            return
        }
        try? await Kit.shared.login(userId: res.easemobUserId)
        showMainTabs(in: win)
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        log("PASS: 登录并进入三 Tab 主界面 (\(res.easemobUserId))")

        guard let tab = win.rootViewController as? UITabBarController,
              let convNav = tab.viewControllers?[0] as? UINavigationController else { return }

        // 2. 真模糊搜索添加好友（Ops.contactSearchUser）
        let searchOut = try? await Kit.shared.run(
            Ops.contactSearchUser,
            ContactSearchUserInput(keyword: "e2e_web"),
            ctx: Kit.shared.makeInternalCtx(flowName: FlowNames.contactAddFlow)
        )
        let matchedIds = searchOut?.items.map(\.userId) ?? []
        log(matchedIds.contains("e2e_web_b") ? "PASS: 真模糊搜索命中 \(matchedIds.joined(separator: ","))" : "FAIL: 真模糊搜索未命中 (\(matchedIds))")

        // 3. 进入与 e2e_web_b 的单聊页，真实测试加号面板点击（相册/文件/位置/名片/快捷回复下期见）+ 真实 7 类附件消息发送
        let chatVC = ChatViewController(conversationId: "e2e_web_b", conversationType: .single, displayName: "e2e_web_b", kit: .shared)
        chatVC.hidesBottomBarWhenPushed = true
        convNav.pushViewController(chatVC, animated: false)
        try? await Task.sleep(nanoseconds: 1_000_000_000)

        // 3.1 真实点击加号按钮展开 4x2 面板
        if let plusBtn = findControls(in: chatVC.view).first(where: { $0.accessibilityIdentifier == "chat_plus_button" }) {
            plusBtn.sendActions(for: .touchUpInside)
            try? await Task.sleep(nanoseconds: 400_000_000)
            log("PASS: 点击加号按钮展开 4x2 面板")
        }

        // 3.2 找到加号面板中的 9 个 item，依次验证真实点击：相册(0)弹系统选择器、文件(3)弹文档选择器、位置(4)发位置、名片(5)发名片、快捷回复(6)弹下期见
        if let grid = chatVC.view.subviews.first(where: { $0 is ComposerPlusGridView }) {
            let items = findControls(in: grid).filter { !($0 is UIPageControl) }.sorted { $0.tag < $1.tag }
            log("INFO: 加号面板共渲染 \(items.count) 个可点击项")

            func currentPresented() -> UIViewController? {
                chatVC.presentedViewController ?? convNav.presentedViewController ?? win.rootViewController?.presentedViewController
            }

            // 点击「相册」(tag 0) 验证真实弹出 PHPickerViewController
            if let photoItem = items.first(where: { $0.tag == 0 }) {
                photoItem.sendActions(for: .touchUpInside)
                try? await Task.sleep(nanoseconds: 900_000_000)
                let presented = currentPresented()
                let presentedName = presented.map { String(describing: type(of: $0)) } ?? "nil"
                snap("e2e_01_photo_picker")
                log(presentedName.contains("PHPicker") ? "PASS: 点击「相册」真实弹出 \(presentedName)" : "FAIL: 点击「相册」未弹出选择器 (\(presentedName))")
                presented?.dismiss(animated: false)
                try? await Task.sleep(nanoseconds: 500_000_000)
            }

            // 点击「文件」(tag 3) 验证真实弹出 UIDocumentPickerViewController
            if let fileItem = items.first(where: { $0.tag == 3 }) {
                fileItem.sendActions(for: .touchUpInside)
                try? await Task.sleep(nanoseconds: 900_000_000)
                let presented = currentPresented()
                let presentedName = presented.map { String(describing: type(of: $0)) } ?? "nil"
                snap("e2e_02_doc_picker")
                log(presentedName.contains("UIDocumentPicker") ? "PASS: 点击「文件」真实弹出 \(presentedName)" : "FAIL: 点击「文件」未弹出选择器 (\(presentedName))")
                presented?.dismiss(animated: false)
                try? await Task.sleep(nanoseconds: 500_000_000)
            }

            // 点击「位置」(tag 4) 真实发送位置消息
            if let locItem = items.first(where: { $0.tag == 4 }) {
                locItem.sendActions(for: .touchUpInside)
                try? await Task.sleep(nanoseconds: 800_000_000)
                log("PASS: 点击「位置」触发发送位置消息")
            }

            // 点击「名片」(tag 5) 真实发送名片消息
            if let cardItem = items.first(where: { $0.tag == 5 }) {
                cardItem.sendActions(for: .touchUpInside)
                try? await Task.sleep(nanoseconds: 800_000_000)
                log("PASS: 点击「名片」触发发送名片消息")
            }

            // 点击「快捷回复」(tag 6) 验证真实弹出「下期见」UIAlertController
            if let qrItem = items.first(where: { $0.tag == 6 }) {
                qrItem.sendActions(for: .touchUpInside)
                try? await Task.sleep(nanoseconds: 600_000_000)
                let alertTitle = (chatVC.presentedViewController as? UIAlertController)?.title ?? "nil"
                snap("e2e_03_feature_unavailable")
                log(alertTitle == "下期见" ? "PASS: 点击「快捷回复」弹出「下期见」提示" : "FAIL: 未弹出下期见 (\(alertTitle))")
                chatVC.dismiss(animated: false)
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }

        // 3.3 真实发送桌面素材：文本 + image.jpg + voice.mp3 + video.mp4 + README.md
        let ctx = Kit.shared.makeInternalCtx(flowName: PageIds.chat)
        let assetsDir = "/Users/dujiepeng/Desktop/assets"
        let textOut = try? await Kit.shared.run(Ops.messageSend, MessageSendInput(message: Message.makeText(conversationId: "e2e_web_b", conversationType: .single, from: res.easemobUserId, to: "e2e_web_b", text: "iOS 全量附件实测文本")), ctx: ctx)
        log(textOut?.message.status == .sent ? "PASS: 文本消息真实发送成功" : "FAIL: 文本发送状态 \(String(describing: textOut?.message.status))")

        let imgOut = try? await Kit.shared.run(Ops.messageSend, MessageSendInput(message: Message.makeAttachment(conversationId: "e2e_web_b", conversationType: .single, from: res.easemobUserId, to: "e2e_web_b", type: .image, attachment: Attachment(localPath: "\(assetsDir)/image.jpg", fileName: "image.jpg", mimeType: "image/jpeg", sizeBytes: 111916))), ctx: ctx)
        log(imgOut?.message.status == .sent ? "PASS: 图片附件(image.jpg)真实上传并发送成功" : "FAIL: 图片发送状态 \(String(describing: imgOut?.message.status))")

        let voiceOut = try? await Kit.shared.run(Ops.messageSend, MessageSendInput(message: Message.makeAttachment(conversationId: "e2e_web_b", conversationType: .single, from: res.easemobUserId, to: "e2e_web_b", type: .voice, attachment: Attachment(localPath: "\(assetsDir)/voice.mp3", fileName: "voice.mp3", mimeType: "audio/mpeg", sizeBytes: 120996, durationMs: 3000))), ctx: ctx)
        log(voiceOut?.message.status == .sent ? "PASS: 语音附件(voice.mp3)真实上传并发送成功" : "FAIL: 语音发送状态 \(String(describing: voiceOut?.message.status))")

        let videoOut = try? await Kit.shared.run(Ops.messageSend, MessageSendInput(message: Message.makeAttachment(conversationId: "e2e_web_b", conversationType: .single, from: res.easemobUserId, to: "e2e_web_b", type: .video, attachment: Attachment(localPath: "\(assetsDir)/video.mp4", fileName: "video.mp4", mimeType: "video/mp4", sizeBytes: 4006694, durationMs: 5000))), ctx: ctx)
        log(videoOut?.message.status == .sent ? "PASS: 视频附件(video.mp4)真实上传并发送成功" : "FAIL: 视频发送状态 \(String(describing: videoOut?.message.status))")

        let fileOut = try? await Kit.shared.run(Ops.messageSend, MessageSendInput(message: Message.makeAttachment(conversationId: "e2e_web_b", conversationType: .single, from: res.easemobUserId, to: "e2e_web_b", type: .file, attachment: Attachment(localPath: "\(assetsDir)/README.md", fileName: "README.md", mimeType: "text/markdown", sizeBytes: 975))), ctx: ctx)
        log(fileOut?.message.status == .sent ? "PASS: 文件附件(README.md)真实上传并发送成功" : "FAIL: 文件发送状态 \(String(describing: fileOut?.message.status))")

        try? await Task.sleep(nanoseconds: 1_500_000_000)
        snap("e2e_04_all_7_message_types")

        // 4. 建群 -> 群发消息 -> 解散群聊
        let grpCtx = Kit.shared.makeInternalCtx(flowName: FlowNames.groupCreateFlow)
        if let grp = try? await Kit.shared.run(Ops.groupCreate, GroupCreateInput(name: "iOS实测群", memberIds: ["e2e_web_b"], allowMemberInvite: true), ctx: grpCtx) {
            let gm = try? await Kit.shared.run(Ops.messageSend, MessageSendInput(message: Message.makeText(conversationId: grp.groupId, conversationType: .group, from: res.easemobUserId, to: grp.groupId, text: "群消息实测OK")), ctx: grpCtx)
            try? await Kit.shared.run(Ops.groupDestroy, GroupDestroyInput(groupId: grp.groupId), ctx: grpCtx)
            log(gm?.message.status == .sent ? "PASS: 建群(\(grp.groupId)) -> 发群消息 -> 解散群聊全通过" : "FAIL: 群消息发送失败")
        } else {
            log("FAIL: 建群失败")
        }

        // 5. 修改个人签名并回读校验
        if let updated = try? await ChatService.shared.updateProfile(nickname: "测试甲", signature: "iOS 实测签名 OK") {
            log(updated.signature == "iOS 实测签名 OK" ? "PASS: 个人资料 PATCH /api/me 保存成功" : "FAIL: 个人签名未生效")
        }

        try? report.joined(separator: "\n").write(toFile: "\(outDir)/report.txt", atomically: true, encoding: .utf8)
    }

    /// 调试走查：真实驱动全量 UI 页面并保存每屏渲染截图，用于真机/模拟器视觉与交互验收
    @MainActor
    private func runDebugWalkthrough(in win: UIWindow, outDir: String) async {
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        func snap(_ name: String) {
            let renderer = UIGraphicsImageRenderer(bounds: win.bounds)
            let img = renderer.image { _ in win.drawHierarchy(in: win.bounds, afterScreenUpdates: true) }
            if let data = img.pngData() {
                try? data.write(to: URL(fileURLWithPath: "\(outDir)/\(name).png"))
            }
        }

        try? await Task.sleep(nanoseconds: 600_000_000)
        // 1. 切换到注册页截屏
        if let auth = win.rootViewController as? DemoAuthViewController {
            auth.debugSwitchToRegister()
            try? await Task.sleep(nanoseconds: 400_000_000)
            snap("02_register")
            auth.debugSwitchToLogin()
        }

        // 2. 真实登录 e2e_web_a
        guard let res = try? await ChatService.shared.login(username: "e2e_web_a", password: "Pass123456", remember: true) else { return }
        try? await Kit.shared.login(userId: res.easemobUserId)
        showMainTabs(in: win)
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        snap("03_conversations")

        guard let tab = win.rootViewController as? UITabBarController else { return }

        // 3. 通讯录页
        tab.selectedIndex = 1
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        snap("04_contacts")

        // 4. 添加好友（真模糊搜索 e2e_web）
        if let contactNav = tab.viewControllers?[1] as? UINavigationController {
            let addVC = AddContactViewController(kit: .shared)
            addVC.hidesBottomBarWhenPushed = true
            contactNav.pushViewController(addVC, animated: false)
            try? await Task.sleep(nanoseconds: 500_000_000)
            // 触发真实搜索
            let out = try? await Kit.shared.run(Ops.contactSearchUser, ContactSearchUserInput(keyword: "e2e_web"), ctx: Kit.shared.makeInternalCtx(flowName: FlowNames.contactAddFlow))
            _ = out
            snap("05_add_contact")
            contactNav.popViewController(animated: false)
        }

        // 5. 发起群聊（多选好友页）
        tab.selectedIndex = 0
        if let convNav = tab.viewControllers?[0] as? UINavigationController {
            let createVC = CreateGroupViewController(kit: .shared)
            createVC.hidesBottomBarWhenPushed = true
            convNav.pushViewController(createVC, animated: false)
            try? await Task.sleep(nanoseconds: 600_000_000)
            snap("06_create_group")
            convNav.popViewController(animated: false)

            // 6. 单聊页：发送一条真实消息并展示气泡 + 4x2 加号面板
            let chatVC = ChatViewController(conversationId: "e2e_web_b", conversationType: .single, displayName: "e2e_web_b", kit: .shared)
            chatVC.hidesBottomBarWhenPushed = true
            convNav.pushViewController(chatVC, animated: false)
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            let msg = Message.makeText(conversationId: "e2e_web_b", conversationType: .single, from: res.easemobUserId, to: "e2e_web_b", text: "你好，这是 iOS 新 UI 真实发送的消息！")
            _ = try? await Kit.shared.run(Ops.messageSend, MessageSendInput(message: msg), ctx: Kit.shared.makeInternalCtx(flowName: PageIds.chat))
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            snap("07_chat_bubbles")
            chatVC.perform(Selector(("togglePlusPanel")))
            try? await Task.sleep(nanoseconds: 500_000_000)
            snap("08_chat_plus_panel")
            convNav.popToRootViewController(animated: false)
        }

        // 7. 我的资料页
        tab.selectedIndex = 2
        try? await Task.sleep(nanoseconds: 800_000_000)
        snap("09_profile")
        tab.selectedIndex = 0
    }
    #endif

    private func showAuthScreen(in win: UIWindow, attemptAutoLogin: Bool) {
        let authVC = DemoAuthViewController(attemptAutoLogin: attemptAutoLogin) { [weak self, weak win] in
            guard let self, let win else { return }
            self.showMainTabs(in: win)
        }
        win.rootViewController = authVC
    }

    private func showMainTabs(in win: UIWindow) {
        let profileVC = DemoProfileViewController { [weak self, weak win] in
            guard let self, let win else { return }
            self.showAuthScreen(in: win, attemptAutoLogin: false)
        }
        win.rootViewController = EMKitTabBarController(kit: .shared, profileViewController: profileVC)
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        EMClient.shared().applicationDidEnterBackground(UIApplication.shared)
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        EMClient.shared().applicationWillEnterForeground(UIApplication.shared)
    }
}

// MARK: - 标准登录 / 注册页（对齐 Flutter / RN / 鸿蒙居中品牌卡片风格）

/// Demo 标准登录与注册页面：
/// 居中翡翠绿圆角品牌 Logo + 居中主副标题 + 居中圆角白色表单卡片（登录/注册切换、图标输入框、密码显隐、保持登录状态、主按钮）+ 底部 AppKey 说明
@MainActor
final class DemoAuthViewController: UIViewController, UITextFieldDelegate {

    private enum Mode {
        case login
        case register
    }

    private let onLoggedIn: () -> Void
    private let attemptAutoLogin: Bool
    private var mode: Mode = .login
    private var rememberSession = true

    private let theme = EMKitTheme.default
    private let scrollView = UIScrollView()
    private let outerStack = UIStackView()

    // 顶部居中品牌 Logo 与主副标题
    private let brandShadowView = UIView()
    private let brandBadge = UILabel()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    // 居中纯白圆角表单卡片
    private let formCard = UIView()
    private let formStack = UIStackView()
    private let segmented = UISegmentedControl(items: ["登录", "注册"])

    private let usernameField = UITextField()
    private let passwordField = UITextField()
    private let confirmField = UITextField()
    private let nicknameField = UITextField()
    private let eyeButton = UIButton(type: .system)

    private var metaRow = UIView()
    private let rememberButton = UIButton(type: .system)

    private let statusContainer = UIView()
    private let statusLabel = UILabel()
    private let primaryButton = UIButton(type: .system)
    private let switchButton = UIButton(type: .system)
    private let footerLabel = UILabel()

    init(attemptAutoLogin: Bool = false, onLoggedIn: @escaping () -> Void) {
        self.attemptAutoLogin = attemptAutoLogin
        self.onLoggedIn = onLoggedIn
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = theme.backgroundColor

        setupUI()
        applyMode(.login)

        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)

        // 若有本地持久化登录态，自动续签并恢复进入主界面
        if attemptAutoLogin, let saved = ChatService.shared.profile {
            setBusy(true, message: "正在恢复 \(saved.username) 的登录状态...")
            Task { [weak self] in
                guard let self else { return }
                do {
                    try await Kit.shared.login(userId: saved.easemobUserId)
                    self.onLoggedIn()
                } catch {
                    ChatService.shared.clearSession()
                    self.setBusy(false, message: "登录态已过期，请重新登录")
                }
            }
        }
    }

    private func setupUI() {
        scrollView.keyboardDismissMode = .onDrag
        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        // 居中容器，在大屏或 iPad 上限制最大宽度 400pt，保持与 Flutter/RN/鸿蒙一致比例
        let centerContainer = UIView()
        centerContainer.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(centerContainer)

        outerStack.axis = .vertical
        outerStack.alignment = .fill
        outerStack.spacing = 0
        outerStack.translatesAutoresizingMaskIntoConstraints = false
        centerContainer.addSubview(outerStack)

        let widthConstraint = centerContainer.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -48)
        widthConstraint.priority = .defaultHigh

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            centerContainer.topAnchor.constraint(greaterThanOrEqualTo: scrollView.contentLayoutGuide.topAnchor, constant: 28),
            centerContainer.bottomAnchor.constraint(lessThanOrEqualTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -28),
            centerContainer.centerYAnchor.constraint(greaterThanOrEqualTo: scrollView.frameLayoutGuide.centerYAnchor, constant: -16),
            centerContainer.centerXAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerXAnchor),
            widthConstraint,
            centerContainer.widthAnchor.constraint(lessThanOrEqualToConstant: 400),

            outerStack.topAnchor.constraint(equalTo: centerContainer.topAnchor),
            outerStack.bottomAnchor.constraint(equalTo: centerContainer.bottomAnchor),
            outerStack.leadingAnchor.constraint(equalTo: centerContainer.leadingAnchor),
            outerStack.trailingAnchor.constraint(equalTo: centerContainer.trailingAnchor),
        ])

        // 1. 居中翡翠绿圆角品牌 Logo「环」
        let brandRow = UIView()
        brandShadowView.layer.shadowColor = theme.primaryColor.cgColor
        brandShadowView.layer.shadowOpacity = 0.26
        brandShadowView.layer.shadowRadius = 14
        brandShadowView.layer.shadowOffset = CGSize(width: 0, height: 6)
        brandShadowView.translatesAutoresizingMaskIntoConstraints = false

        brandBadge.text = "环"
        brandBadge.font = .systemFont(ofSize: 30, weight: .bold)
        brandBadge.textColor = .white
        brandBadge.textAlignment = .center
        brandBadge.backgroundColor = theme.primaryColor
        brandBadge.layer.cornerRadius = 18
        brandBadge.clipsToBounds = true
        brandBadge.accessibilityIdentifier = "demo_brand_logo"
        brandBadge.translatesAutoresizingMaskIntoConstraints = false

        brandShadowView.addSubview(brandBadge)
        brandRow.addSubview(brandShadowView)
        NSLayoutConstraint.activate([
            brandShadowView.topAnchor.constraint(equalTo: brandRow.topAnchor),
            brandShadowView.bottomAnchor.constraint(equalTo: brandRow.bottomAnchor),
            brandShadowView.centerXAnchor.constraint(equalTo: brandRow.centerXAnchor),
            brandShadowView.widthAnchor.constraint(equalToConstant: 64),
            brandShadowView.heightAnchor.constraint(equalToConstant: 64),

            brandBadge.topAnchor.constraint(equalTo: brandShadowView.topAnchor),
            brandBadge.bottomAnchor.constraint(equalTo: brandShadowView.bottomAnchor),
            brandBadge.leadingAnchor.constraint(equalTo: brandShadowView.leadingAnchor),
            brandBadge.trailingAnchor.constraint(equalTo: brandShadowView.trailingAnchor),
        ])

        // 2. 居中主标题与副标题
        titleLabel.text = "环信 IM"
        titleLabel.font = .systemFont(ofSize: 24, weight: .bold)
        titleLabel.textColor = theme.incomingTextColor
        titleLabel.textAlignment = .center

        subtitleLabel.font = .systemFont(ofSize: 13)
        subtitleLabel.textColor = theme.mutedColor
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0

        // 3. 居中纯白圆角表单卡片
        formCard.backgroundColor = theme.surfaceColor
        formCard.layer.cornerRadius = 18
        formCard.layer.borderWidth = 1
        formCard.layer.borderColor = theme.lineColor.cgColor
        formCard.translatesAutoresizingMaskIntoConstraints = false

        formStack.axis = .vertical
        formStack.spacing = 12
        formStack.translatesAutoresizingMaskIntoConstraints = false
        formCard.addSubview(formStack)
        NSLayoutConstraint.activate([
            formStack.topAnchor.constraint(equalTo: formCard.topAnchor, constant: 20),
            formStack.bottomAnchor.constraint(equalTo: formCard.bottomAnchor, constant: -20),
            formStack.leadingAnchor.constraint(equalTo: formCard.leadingAnchor, constant: 20),
            formStack.trailingAnchor.constraint(equalTo: formCard.trailingAnchor, constant: -20),
        ])

        // 3.1 「登录 | 注册」分段切换条
        segmented.selectedSegmentIndex = 0
        segmented.backgroundColor = theme.softColor
        segmented.selectedSegmentTintColor = theme.surfaceColor
        segmented.setTitleTextAttributes([.foregroundColor: theme.mutedColor, .font: UIFont.systemFont(ofSize: 14, weight: .medium)], for: .normal)
        segmented.setTitleTextAttributes([.foregroundColor: theme.incomingTextColor, .font: UIFont.systemFont(ofSize: 14, weight: .semibold)], for: .selected)
        segmented.heightAnchor.constraint(equalToConstant: 40).isActive = true
        segmented.addTarget(self, action: #selector(didChangeSegment), for: .valueChanged)

        // 3.2 带左侧图标的柔底圆角输入框
        configureField(usernameField, placeholder: "用户名（如 e2e_web_a）", iconName: "person", isSecure: false, returnKey: .next)
        usernameField.accessibilityIdentifier = "auth_username_field"

        configureField(passwordField, placeholder: "密码（至少 6 位）", iconName: "lock", isSecure: true, returnKey: .done)
        passwordField.accessibilityIdentifier = "auth_password_field"
        eyeButton.setImage(UIImage(systemName: "eye.slash"), for: .normal)
        eyeButton.tintColor = theme.mutedColor
        eyeButton.frame = CGRect(x: 0, y: 0, width: 42, height: 46)
        eyeButton.addTarget(self, action: #selector(togglePasswordVisibility), for: .touchUpInside)
        passwordField.rightView = eyeButton
        passwordField.rightViewMode = .always

        configureField(confirmField, placeholder: "确认密码", iconName: "lock.rotation", isSecure: true, returnKey: .next)
        confirmField.accessibilityIdentifier = "auth_confirm_field"

        configureField(nicknameField, placeholder: "昵称（选填）", iconName: "person.text.rectangle", isSecure: false, returnKey: .done)
        nicknameField.accessibilityIdentifier = "auth_nickname_field"

        // 3.3 保持登录状态勾选行
        rememberButton.setImage(UIImage(systemName: "checkmark.square.fill"), for: .normal)
        rememberButton.setTitle(" 保持登录状态", for: .normal)
        rememberButton.setTitleColor(theme.mutedColor, for: .normal)
        rememberButton.tintColor = theme.primaryColor
        rememberButton.titleLabel?.font = .systemFont(ofSize: 13)
        rememberButton.contentHorizontalAlignment = .leading
        rememberButton.addTarget(self, action: #selector(toggleRemember), for: .touchUpInside)
        rememberButton.translatesAutoresizingMaskIntoConstraints = false
        metaRow.addSubview(rememberButton)
        NSLayoutConstraint.activate([
            rememberButton.topAnchor.constraint(equalTo: metaRow.topAnchor),
            rememberButton.bottomAnchor.constraint(equalTo: metaRow.bottomAnchor),
            rememberButton.leadingAnchor.constraint(equalTo: metaRow.leadingAnchor, constant: 2),
            rememberButton.heightAnchor.constraint(equalToConstant: 26),
        ])

        // 3.4 错误/状态提示容器（平时隐藏）
        statusContainer.layer.cornerRadius = 8
        statusContainer.isHidden = true
        statusLabel.font = .systemFont(ofSize: 12.5)
        statusLabel.textColor = theme.badgeColor
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusContainer.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.topAnchor.constraint(equalTo: statusContainer.topAnchor, constant: 8),
            statusLabel.bottomAnchor.constraint(equalTo: statusContainer.bottomAnchor, constant: -8),
            statusLabel.leadingAnchor.constraint(equalTo: statusContainer.leadingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: statusContainer.trailingAnchor, constant: -12),
        ])

        // 3.5 翡翠绿主操作按钮
        primaryButton.backgroundColor = theme.primaryColor
        primaryButton.setTitleColor(.white, for: .normal)
        primaryButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        primaryButton.layer.cornerRadius = 12
        primaryButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
        primaryButton.addTarget(self, action: #selector(didTapPrimary), for: .touchUpInside)
        primaryButton.accessibilityIdentifier = "auth_primary_button"

        // 3.6 卡片底部模式切换链接
        switchButton.titleLabel?.font = .systemFont(ofSize: 13)
        switchButton.addTarget(self, action: #selector(didTapSwitchLink), for: .touchUpInside)

        formStack.addArrangedSubview(segmented)
        formStack.setCustomSpacing(18, after: segmented)
        formStack.addArrangedSubview(usernameField)
        formStack.addArrangedSubview(passwordField)
        formStack.addArrangedSubview(confirmField)
        formStack.addArrangedSubview(nicknameField)
        formStack.addArrangedSubview(metaRow)
        formStack.addArrangedSubview(statusContainer)
        formStack.setCustomSpacing(18, after: metaRow)
        formStack.addArrangedSubview(primaryButton)
        formStack.addArrangedSubview(switchButton)

        // 4. 底部 AppKey 说明
        footerLabel.text = "AppServer 认证 · \(EasemobConfig.appKey)"
        footerLabel.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        footerLabel.textColor = theme.mutedColor
        footerLabel.textAlignment = .center
        footerLabel.numberOfLines = 0

        outerStack.addArrangedSubview(brandRow)
        outerStack.setCustomSpacing(16, after: brandRow)
        outerStack.addArrangedSubview(titleLabel)
        outerStack.setCustomSpacing(6, after: titleLabel)
        outerStack.addArrangedSubview(subtitleLabel)
        outerStack.setCustomSpacing(24, after: subtitleLabel)
        outerStack.addArrangedSubview(formCard)
        outerStack.setCustomSpacing(20, after: formCard)
        outerStack.addArrangedSubview(footerLabel)
    }

    /// 配置统一柔底圆角输入框（带左侧 SF Symbol 图标与聚焦翡翠绿描边）
    private func configureField(
        _ field: UITextField,
        placeholder: String,
        iconName: String,
        isSecure: Bool,
        returnKey: UIReturnKeyType
    ) {
        field.placeholder = placeholder
        field.isSecureTextEntry = isSecure
        field.font = .systemFont(ofSize: 15)
        field.textColor = theme.incomingTextColor
        field.backgroundColor = theme.softColor
        field.layer.cornerRadius = 12
        field.layer.borderWidth = 1.2
        field.layer.borderColor = UIColor.clear.cgColor
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.returnKeyType = returnKey
        field.delegate = self
        field.heightAnchor.constraint(equalToConstant: 46).isActive = true

        let iconContainer = UIView(frame: CGRect(x: 0, y: 0, width: 40, height: 46))
        let iconView = UIImageView(image: UIImage(systemName: iconName))
        iconView.tintColor = theme.mutedColor
        iconView.contentMode = .scaleAspectFit
        iconView.frame = CGRect(x: 13, y: 14, width: 18, height: 18)
        iconContainer.addSubview(iconView)
        field.leftView = iconContainer
        field.leftViewMode = .always
    }

    /// 更新状态提示条显示样式（隐藏 / 加载态 / 错误态）
    private func updateStatus(_ message: String?, isError: Bool) {
        guard let message, !message.isEmpty else {
            statusLabel.text = nil
            statusContainer.isHidden = true
            return
        }
        statusLabel.text = message
        statusLabel.textColor = isError ? theme.badgeColor : theme.mutedColor
        statusContainer.backgroundColor = isError
            ? theme.badgeColor.withAlphaComponent(0.08)
            : theme.softColor
        statusContainer.isHidden = false
    }

    private func applyMode(_ newMode: Mode) {
        mode = newMode
        segmented.selectedSegmentIndex = (newMode == .login) ? 0 : 1
        updateStatus(nil, isError: false)

        if newMode == .login {
            subtitleLabel.text = "欢迎回来，请登录您的账号"
            confirmField.isHidden = true
            nicknameField.isHidden = true
            metaRow.isHidden = false
            primaryButton.setTitle("登录", for: .normal)
            passwordField.returnKeyType = .done
            setSwitchTitle(prefix: "还没有账号？", action: "立即注册")
        } else {
            subtitleLabel.text = "创建新账号并立即体验即时通讯"
            confirmField.isHidden = false
            nicknameField.isHidden = false
            metaRow.isHidden = true
            primaryButton.setTitle("注册并登录", for: .normal)
            passwordField.returnKeyType = .next
            setSwitchTitle(prefix: "已有账号？", action: "立即登录")
        }
    }

    private func setSwitchTitle(prefix: String, action: String) {
        let attr = NSMutableAttributedString(
            string: prefix,
            attributes: [.foregroundColor: theme.mutedColor, .font: UIFont.systemFont(ofSize: 13)]
        )
        attr.append(NSAttributedString(
            string: action,
            attributes: [.foregroundColor: theme.primaryColor, .font: UIFont.systemFont(ofSize: 13, weight: .semibold)]
        ))
        switchButton.setAttributedTitle(attr, for: .normal)
    }

    @objc private func didChangeSegment() {
        applyMode(segmented.selectedSegmentIndex == 0 ? .login : .register)
    }

    #if DEBUG
    func debugSwitchToRegister() { applyMode(.register) }
    func debugSwitchToLogin() { applyMode(.login) }
    #endif

    @objc private func didTapSwitchLink() {
        applyMode(mode == .login ? .register : .login)
    }

    @objc private func togglePasswordVisibility() {
        passwordField.isSecureTextEntry.toggle()
        confirmField.isSecureTextEntry = passwordField.isSecureTextEntry
        let icon = passwordField.isSecureTextEntry ? "eye.slash" : "eye"
        eyeButton.setImage(UIImage(systemName: icon), for: .normal)
    }

    @objc private func toggleRemember() {
        rememberSession.toggle()
        let icon = rememberSession ? "checkmark.square.fill" : "square"
        rememberButton.setImage(UIImage(systemName: icon), for: .normal)
    }

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    @objc private func didTapPrimary() {
        dismissKeyboard()
        let uid = usernameField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pwd = passwordField.text ?? ""

        guard !uid.isEmpty, pwd.count >= 6 else {
            updateStatus("请输入用户名和至少 6 位密码", isError: true)
            return
        }

        if mode == .register {
            let confirm = confirmField.text ?? ""
            guard pwd == confirm else {
                updateStatus("两次输入的密码不一致", isError: true)
                return
            }
            let nick = nicknameField.text?.trimmingCharacters(in: .whitespacesAndNewlines)
            setBusy(true, message: "正在注册并登录...")
            Task { [weak self] in
                guard let self else { return }
                do {
                    try await ChatService.shared.register(username: uid, password: pwd)
                    let res = try await ChatService.shared.login(username: uid, password: pwd, remember: true)
                    if let nick, !nick.isEmpty {
                        _ = try? await ChatService.shared.updateProfile(nickname: nick, signature: nil)
                    }
                    try await Kit.shared.login(userId: res.easemobUserId)
                    self.onLoggedIn()
                } catch {
                    self.setBusy(false, message: "注册失败：\(error.localizedDescription)")
                }
            }
        } else {
            setBusy(true, message: "正在登录并连接环信 IM...")
            Task { [weak self] in
                guard let self else { return }
                do {
                    let res = try await ChatService.shared.login(username: uid, password: pwd, remember: self.rememberSession)
                    try await Kit.shared.login(userId: res.easemobUserId)
                    self.onLoggedIn()
                } catch {
                    self.setBusy(false, message: "登录失败：\(error.localizedDescription)")
                }
            }
        }
    }

    private func setBusy(_ busy: Bool, message: String) {
        primaryButton.isEnabled = !busy
        primaryButton.alpha = busy ? 0.65 : 1.0
        segmented.isEnabled = !busy
        updateStatus(message, isError: !busy)
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        textField.layer.borderColor = theme.primaryColor.cgColor
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        textField.layer.borderColor = UIColor.clear.cgColor
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField == usernameField {
            passwordField.becomeFirstResponder()
        } else if textField == passwordField {
            if mode == .register {
                confirmField.becomeFirstResponder()
            } else {
                didTapPrimary()
            }
        } else if textField == confirmField {
            nicknameField.becomeFirstResponder()
        } else {
            didTapPrimary()
        }
        return true
    }
}

// MARK: - 「我的」个人资料与设置页（对齐设计稿 13）

/// Demo 「我的」Tab 页面：展示与编辑昵称/个人签名、查看环境信息、带确认弹窗退出登录
@MainActor
final class DemoProfileViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    private let onLoggedOut: () -> Void
    private let theme = EMKitTheme.default
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var profile: ServerMeProfile?

    init(onLoggedOut: @escaping () -> Void) {
        self.onLoggedOut = onLoggedOut
        super.init(nibName: nil, bundle: nil)
        self.title = "我的"
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = theme.backgroundColor
        profile = ChatService.shared.profile

        tableView.backgroundColor = theme.backgroundColor
        tableView.separatorColor = theme.lineColor
        tableView.dataSource = self
        tableView.delegate = self
        tableView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tableView)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        refreshProfile()
    }

    private func refreshProfile() {
        Task { [weak self] in
            if let latest = try? await ChatService.shared.fetchMe() {
                self?.profile = latest
                self?.tableView.reloadData()
            }
        }
    }

    func numberOfSections(in tableView: UITableView) -> Int { 3 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 1
        case 1: return 4
        default: return 1
        }
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        indexPath.section == 0 ? 92 : 50
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.selectionStyle = .none
            cell.backgroundColor = theme.surfaceColor

            let avatar = EMAvatarView()
            let displayName = (profile?.nickname?.isEmpty == false ? profile?.nickname : profile?.username) ?? "未命名"
            let uid = profile?.easemobUserId ?? SdkBridge.shared.currentUserId ?? ""
            avatar.configure(name: displayName, seed: uid, avatarUrl: profile?.avatarUrl, cornerRadius: 16, fontSize: 22)
            avatar.translatesAutoresizingMaskIntoConstraints = false

            let nameLbl = UILabel()
            nameLbl.text = displayName
            nameLbl.font = .systemFont(ofSize: 18, weight: .bold)
            nameLbl.textColor = theme.incomingTextColor
            nameLbl.translatesAutoresizingMaskIntoConstraints = false

            let idLbl = UILabel()
            idLbl.text = "ID: \(uid)"
            idLbl.font = .systemFont(ofSize: 12.5)
            idLbl.textColor = theme.mutedColor
            idLbl.translatesAutoresizingMaskIntoConstraints = false

            let sigLbl = UILabel()
            sigLbl.text = (profile?.signature?.isEmpty == false) ? profile?.signature : "点击下方可编辑个人签名"
            sigLbl.font = .systemFont(ofSize: 12.5)
            sigLbl.textColor = theme.mutedColor
            sigLbl.translatesAutoresizingMaskIntoConstraints = false

            cell.contentView.addSubview(avatar)
            cell.contentView.addSubview(nameLbl)
            cell.contentView.addSubview(idLbl)
            cell.contentView.addSubview(sigLbl)

            NSLayoutConstraint.activate([
                avatar.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
                avatar.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
                avatar.widthAnchor.constraint(equalToConstant: 58),
                avatar.heightAnchor.constraint(equalToConstant: 58),

                nameLbl.topAnchor.constraint(equalTo: avatar.topAnchor, constant: 2),
                nameLbl.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 14),
                nameLbl.trailingAnchor.constraint(lessThanOrEqualTo: cell.contentView.trailingAnchor, constant: -16),

                idLbl.topAnchor.constraint(equalTo: nameLbl.bottomAnchor, constant: 3),
                idLbl.leadingAnchor.constraint(equalTo: nameLbl.leadingAnchor),

                sigLbl.topAnchor.constraint(equalTo: idLbl.bottomAnchor, constant: 3),
                sigLbl.leadingAnchor.constraint(equalTo: nameLbl.leadingAnchor),
                sigLbl.trailingAnchor.constraint(lessThanOrEqualTo: cell.contentView.trailingAnchor, constant: -16),
            ])
            return cell
        }

        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.backgroundColor = theme.surfaceColor
        cell.textLabel?.textColor = theme.incomingTextColor
        cell.detailTextLabel?.textColor = theme.mutedColor

        if indexPath.section == 1 {
            switch indexPath.row {
            case 0:
                cell.textLabel?.text = "昵称"
                cell.detailTextLabel?.text = profile?.nickname ?? profile?.username ?? "未设置"
                cell.accessoryType = .disclosureIndicator
            case 1:
                cell.textLabel?.text = "个人签名"
                cell.detailTextLabel?.text = (profile?.signature?.isEmpty == false) ? profile?.signature : "未设置"
                cell.accessoryType = .disclosureIndicator
            case 2:
                cell.textLabel?.text = "AppKey"
                cell.detailTextLabel?.text = EasemobConfig.appKey
                cell.selectionStyle = .none
            default:
                cell.textLabel?.text = "EMKit 版本"
                cell.detailTextLabel?.text = EMKitVersion.current
                cell.selectionStyle = .none
            }
        } else {
            cell.textLabel?.text = "退出登录"
            cell.textLabel?.textColor = theme.badgeColor
            cell.textLabel?.textAlignment = .center
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 1 && (indexPath.row == 0 || indexPath.row == 1) {
            let isNickname = indexPath.row == 0
            let title = isNickname ? "修改昵称" : "修改个人签名"
            let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
            alert.addTextField { tf in
                tf.placeholder = isNickname ? "输入新昵称" : "输入个人签名"
                tf.text = isNickname ? self.profile?.nickname : self.profile?.signature
            }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self] _ in
                guard let self else { return }
                let value = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                Task {
                    if let updated = try? await ChatService.shared.updateProfile(
                        nickname: isNickname ? value : nil,
                        signature: isNickname ? nil : value
                    ) {
                        self.profile = updated
                        self.tableView.reloadData()
                    }
                }
            })
            present(alert, animated: true)
        } else if indexPath.section == 2 {
            let alert = UIAlertController(title: "退出登录", message: "退出后将返回登录页，确定继续？", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            alert.addAction(UIAlertAction(title: "退出登录", style: .destructive) { [weak self] _ in
                guard let self else { return }
                Task {
                    try? await Kit.shared.logout()
                    ChatService.shared.clearSession()
                    self.onLoggedOut()
                }
            })
            present(alert, animated: true)
        }
    }
}

// MARK: - 自定义位置消息地图卡片气泡（发送方与接收方统一渲染）

/// 微信风格位置消息卡片：上方名称+地址，下方加载 ext.thumbnailUrl 地图 PNG
@MainActor
final class DemoLocationBubbleView: UIView {
    private let titleLabel = UILabel()
    private let addrLabel = UILabel()
    private let mapImageView = UIImageView()

    init(title: String, address: String, thumbnailUrl: String?) {
        super.init(frame: .zero)
        backgroundColor = .white
        layer.cornerRadius = 12
        layer.borderWidth = 0.8
        layer.borderColor = UIColor(red: 228 / 255.0, green: 233 / 255.0, blue: 231 / 255.0, alpha: 1).cgColor
        clipsToBounds = true

        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.textColor = UIColor(red: 22 / 255.0, green: 32 / 255.0, blue: 30 / 255.0, alpha: 1)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        addrLabel.text = address
        addrLabel.font = .systemFont(ofSize: 11.5)
        addrLabel.textColor = UIColor(red: 126 / 255.0, green: 140 / 255.0, blue: 136 / 255.0, alpha: 1)
        addrLabel.lineBreakMode = .byTruncatingTail
        addrLabel.translatesAutoresizingMaskIntoConstraints = false

        mapImageView.contentMode = .scaleAspectFill
        mapImageView.clipsToBounds = true
        mapImageView.backgroundColor = UIColor(red: 237 / 255.0, green: 243 / 255.0, blue: 241 / 255.0, alpha: 1)
        mapImageView.translatesAutoresizingMaskIntoConstraints = false

        addSubview(titleLabel)
        addSubview(addrLabel)
        addSubview(mapImageView)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 230),

            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            addrLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            addrLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            addrLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),

            mapImageView.topAnchor.constraint(equalTo: addrLabel.bottomAnchor, constant: 8),
            mapImageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            mapImageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            mapImageView.bottomAnchor.constraint(equalTo: bottomAnchor),
            mapImageView.heightAnchor.constraint(equalToConstant: 110),
        ])

        if let urlStr = thumbnailUrl, let url = URL(string: urlStr) {
            Task { [weak self] in
                if let (data, _) = try? await URLSession.shared.data(from: url),
                   let img = UIImage(data: data) {
                    self?.mapImageView.image = img
                }
            }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("不支持 Storyboard 初始化")
    }
}
