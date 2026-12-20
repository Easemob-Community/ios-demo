# 变更日志 (CHANGELOG)

所有 `ios-demo`（环信 UIKit 5.x iOS 示例工程）的重要变更均记录在本文件中。

## [0.1.2] - 2026-12-20

- **修改人**：dujiepeng
- **修改时间**：2026-12-20
- **修改版本**：`0.1.2`
- **修改内容**：
  - 升级 `DemoLoginViewController`：新增用户名输入框、密文密码输入框、翡翠绿「登录」与「注册账号」按钮，对接 `server-demo` 的 `/api/register`、`/api/login` 与 `/api/easemob/token` 续签，支持与 Web Demo 同账号互通。

## [0.1.1] - 2026-12-20

- **修改人**：dujiepeng
- **修改时间**：2026-12-20
- **修改版本**：`0.1.1`
- **修改内容**：
  - 适配 iOS 27 强制 UIScene 生命周期：新增 `SceneDelegate` 并在 `Info.plist` 配置 `UIApplicationSceneManifest`，修复在 iOS 27 模拟器（`iPhone 18 Pro`）启动时触发 `EXC_BREAKPOINT (NoSceneLifecycleAdoption)` 闪退的问题。

## [0.1.0] - 2026-12-20

- **修改人**：iOS 端主程
- **修改版本**：`0.1.0`（接入 `EMKit 0.1.0` 一期正式版）
- **修改内容**：
  1. 在 `EasemobDemo.xcodeproj` 中通过本地 SPM（`XCLocalSwiftPackageReference`）引用 `../easemob-uikit-iOS5.x` 的 `EMKit` 产品。
  2. 遵守 Kit / Demo / AppServer 分层边界：由 Demo 层的 `ChatService` 对接本地 `server-demo`（`/api/register` 与 `/api/login`）获取环信 Token，通过 `KitConfig(tokenProvider:)` 注入 `EMKit`。
  3. 在 `AppDelegate` 中完成 SDK 初始化、`Kit.shared.setup`、后续期占位功能事件（`EventNames.featureUnavailable`）“下期见”弹窗监听，以及登录页（`DemoLoginViewController`）登录成功后进入 `EMKitTabBarController` 主界面。
  4. 更新应用版本号至 `0.1.0`，并在 `iPhone 13 mini` 模拟器上通过 `xcodebuild build` 编译验证。
