# 变更日志 (CHANGELOG)

所有 `ios-demo`（环信 UIKit 5.x iOS 示例工程）的重要变更均记录在本文件中。

## [0.2.2] - 2026-12-20

- **修改人**：dujiepeng
- **修改时间**：2026-12-20
- **修改版本**：`0.2.2`
- **修改内容**：
  - **登录/注册页对齐 Flutter / RN / 鸿蒙居中品牌卡片风格**：重构 `DemoAuthViewController`，改为「居中 64×64 翡翠绿圆角品牌 Logo（带柔和投影）+ 居中主副标题 + 居中纯白圆角表单卡片（内含登录/注册分段切换、带图标柔底输入框与聚焦翡翠绿描边、密码显隐、保持登录状态、翡翠绿主按钮）+ 底部 AppKey 说明」。

## [0.2.1] - 2026-12-20

- **修改人**：dujiepeng
- **修改时间**：2026-12-20
- **修改版本**：`0.2.1`
- **修改内容**：
  - 完整示范位置消息扩展点闭环：通过 `addBeforeSendMiddleware` / `addAfterReceiveMiddleware` 为 `location` 消息自动写入/补齐 `ext.thumbnailUrl`（指向 `server-demo` `/api/mock-map` 动态 PNG 地图接口），通过 `registerMessageRenderer(for: MessageTypeIds.location)` 注册 `DemoLocationBubbleView` 实现发送方与接收方统一渲染微信风格位置地图卡片，并覆盖 `Ops.locationView` 展示位置详情。

## [0.2.0] - 2026-12-20

- **修改人**：dujiepeng
- **修改时间**：2026-12-20
- **修改版本**：`0.2.0`
- **修改内容**：
  1. **标准登录/注册页对齐设计稿（`01` & `01b`）**：重写 `DemoAuthViewController`，补齐翡翠绿品牌标「环」、「登录 / 注册」分段切换、密码显隐开关、「保持登录状态」持久化与冷启动自动恢复登录、注册页确认密码/昵称选填及「注册并登录」一键闭环。
  2. **新增「我的」个人资料页（`DemoProfileViewController`）**：展示头像、昵称、环信 ID 与个人签名，支持在线编辑昵称与个人签名（对接 `server-demo` `GET/PATCH /api/me`）以及带确认弹窗的退出登录。
  3. **接入真模糊搜索**：在 `AppDelegate` 覆盖 `Ops.contactSearchUser`，对接 `server-demo` `/api/users/search`。
  4. **补齐系统权限描述**：在 `Info.plist` 添加相册、相机与麦克风权限描述，并在双台 iOS 模拟器完成真实端到端互通与全屏视觉验收。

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
