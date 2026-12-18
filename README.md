# ios-demo

环信 UIKit（EMKit）的 iOS 集成示例，全部使用 Swift。最低支持 iOS 15，依赖通过 Swift Package Manager 管理，不使用 CocoaPods。

## 运行

```bash
open EasemobDemo.xcodeproj
```

首次打开时 Xcode 会自动拉取环信 SDK（`https://github.com/easemob/HyphenateChat_iOS`，5.2.0 及以上）。

## 配置

AppKey 写在 `EasemobDemo/EasemobConfig.swift` 中，用于初始化 SDK。登录所需的 token 由 server-demo 下发。
