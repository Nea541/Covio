# Covio 0.7.0-internal.38

Covio 0.7.0-internal.38 是内测版。
本版建立 macOS、Windows 和 iOS 共用的内部测试 Release 身份。
本版增加 macOS 和 iOS 的二维码配对、发送、接收和设备信息入口。
本版增加 Rust iroh 单文件传输和目录快照传输。
本版统一 macOS 设置结构，并把屏幕与电源控制收敛到一个入口。
本版修复充电上限附近的主动放电反复触发。
三个平台继续使用 Rust core 与平台原生 UI。
macOS 使用 SwiftUI 和 AppKit。
Windows 使用 Compose Multiplatform。
iOS 使用 SwiftUI。
本版不用于公开分发。

## 系统要求

- macOS 26 或更高版本。
- Apple Silicon Mac（arm64）。
- Windows 11 x64。
- iOS 17 或更高版本。
- 已登记到 Apple 开发团队的 iPhone。

## 安装包

本版同时提供 macOS、Windows 和 iOS 制品。
macOS 包含默认瘦身 DMG、事务安装 PKG 和 App ZIP。
Windows 包含 Compose 便携 ZIP 和 MSI。
iOS 包含已签名的 arm64 IPA。
三个平台使用同一个 `clientVersion`、`buildNumber` 和 Git commit。
默认包不包含模型权重。
模型在用户确认后下载、校验并登记。
本版不构建离线模型 DMG。

从 0.0.2.3 或更早版本升级时，请使用事务安装 PKG。
`0.7.0-internal.32` 和 `.33` 的更新器使用旧仓库路径。
运行 `.32` 或 `.33` 时，请手动安装 `.34` PKG 一次。
从 `.34` 起，更新器使用当前仓库路径并兼容旧签名清单。
事务安装 PKG 最多请求 1 次管理员授权。

## 从 0.6.0-internal.37 到 0.7.0-internal.38 的变化

- 顶部热区加入 180ms 停留意图；快速扫过不会闪开闪收，收起后指针未离开热区也不会连续重复展开。
- Workbench 内点击后保持展开；点击程序界面外或再次触发现有两指手势即可收起。
- 提高 Monitor 卡片对比度和文字字号，修复搜索框、页签和不可用指标的文字截断。
- 降低空闲刷新与重复电源通知，截屏目录只检查新增文件，历史报告跳过重复排序。
- 调大合盖时长上限后按原周期恢复合盖保持，不再需要先开盖或切换策略。

## 验证

- macOS SwiftUI XCTest：1151 个通过，3 个跳过，0 失败。
- 顶部热区自动化覆盖快速扫过、停留展开、收起后重新进入锁和显式入口。
- 隔离预览环境复核 Monitor 页：搜索框与默认页签完整显示，卡片对比度与字号改善。
- 本机事务安装与 helper 握手在发布打包阶段复验。

## 安装

### macOS

1. 下载 `Covio-0.7.0-internal.38.pkg`。
2. 打开 PKG 并完成 1 次管理员授权。
3. PKG 完成 app、helper 和 updater 的事务安装。
4. 打开 `Covio.app`。
5. 打开设置，确认独立设置窗口和 Dock 图标。

### Windows

1. 下载 `Covio-0.7.0-internal.38-windows-x64-portable.zip` 或 `Covio-0.7.0-internal.38-windows-x64.msi`。
2. 解压 ZIP 后运行 `Covio.exe`，或打开 MSI。
3. 启动 Covio。
4. 打开 Devices，确认版本为 `0.7.0-internal.38`。

### iOS

1. 下载 `Covio-0.7.0-internal.38-ios-arm64.ipa`。
2. 使用 Apple Configurator 或 Xcode 的 Devices 窗口安装到已登记 iPhone。
3. 打开 Covio。
4. 打开 Devices，确认版本为 `0.7.0-internal.38`。

**警告：** 此构建使用本地签名。
macOS Gatekeeper 可能阻止此构建。
请到“隐私与安全性”允许应用，或清除隔离属性：

```sh
xattr -dr com.apple.quarantine /Applications/Covio.app
```

## 内测说明

- 使用测试 Mac 或测试 Windows 11 设备。
- 风扇控制会写入 SMC 值，并需要全局特权 helper。
- 首次打开风扇控制后检查 Liquid Glass、预设切换和节点拖动。
- 合盖保持会增加电池消耗。
- 自动更新仅使用 internal 渠道。
- 更新私钥不随 app、Release 或安装包分发。

## 本版不包含

- 离线模型 DMG。
- Developer ID 签名。
- Windows Authenticode 签名。
- Apple 公证。
- 公开分发。
- Intel 或 Universal 2 构建。
- App Store 构建。
