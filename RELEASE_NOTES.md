# Covio 0.7.0-internal.40

Covio 0.7.0-internal.40 是内测版。
本版修复“高于上限时主动放电”在 macOS 校准期间无法工作，以及 Workbench 内部点击误触发收起的问题。
本版复用稳定的发布构建工作树与缓存，减少后续内测发布的重复构建耗时。
本版仅交付 macOS App，使用 SwiftUI 与 AppKit。
本版不用于公开分发。

## 系统要求

- macOS 26 或更高版本。
- Apple Silicon Mac（arm64）。

## 安装包

本版只提供 macOS 制品：默认瘦身 DMG、事务安装 PKG、App ZIP 和自动更新 ZIP。
所有制品使用同一个 `clientVersion`、`buildNumber` 和 Git commit。
默认包不包含模型权重。
模型在用户确认后下载、校验并登记。
本版不构建离线模型 DMG。

从 0.0.2.3 或更早版本升级时，请使用事务安装 PKG。
`0.7.0-internal.32` 和 `.33` 的更新器使用旧仓库路径。
运行 `.32` 或 `.33` 时，请手动安装 `.34` PKG 一次。
从 `.34` 起，更新器使用当前仓库路径并兼容旧签名清单。
事务安装 PKG 最多请求 1 次管理员授权。

## 从 0.7.0-internal.39 到 0.7.0-internal.40 的变化

- 修复 macOS 校准接管时“高于上限时主动放电”被误判为 `calibration` 而无法放电的问题：接通适配器且电量高于上限时继续放电并纠偏用户上限，未接通适配器优先返回 `unplugged`，系统保护仍优先并释放 `SMC CHIE`。
- 修复点击 Workbench 内部界面、Popover 或附属窗口时错误收起面板的问题：只有点击 Workbench 窗口树之外或走主动收起逻辑（Escape、快捷键、再次手势、菜单栏入口）才会收起。
- 发布构建复用稳定的发布工作树与 Xcode / Swift Package 缓存，减少后续内测构建的重复编译耗时。

## 验证

- `PATH="/opt/homebrew/bin:$PATH" COVIO_SIGN_IDENTITY=none bash scripts/test-all.sh` 在发布候选上通过：Rust、Windows、Compose、macOS、iOS、安装事务与 helper 全部通过。
- macOS SwiftUI XCTest：1155 个通过，3 个跳过，0 失败（macOS 27.0.1 build 26A434，Apple Silicon arm64）。
- iOS Simulator XCTest：4 个通过，0 失败。
- 本版继续使用 `0.7.0` 产品版本和 `40` 构建号，发布制品由 `scripts/covio release draft` 从主分支合并提交构建并校验。

## 安装

### macOS

1. 下载 `Covio-0.7.0-internal.40.pkg`。
2. 打开 PKG 并完成 1 次管理员授权。
3. PKG 完成 app、helper 和 updater 的事务安装。
4. 打开 `Covio.app`。
5. 打开设置，确认独立设置窗口和 Dock 图标。

**警告：** 此构建使用本地签名。
macOS Gatekeeper 可能阻止此构建。
请到“隐私与安全性”允许应用，或清除隔离属性：

```sh
xattr -dr com.apple.quarantine /Applications/Covio.app
```

## 内测说明

- 使用测试 Mac。
- 风扇控制会写入 SMC 值，并需要全局特权 helper。
- 首次打开风扇控制后检查 Liquid Glass、预设切换和节点拖动。
- 合盖保持会增加电池消耗。
- 自动更新仅使用 internal 渠道。
- 更新私钥不随 app、Release 或安装包分发。

## 本版不包含

- 离线模型 DMG。
- Developer ID 签名。
- Apple 公证。
- 公开分发。
- Intel 或 Universal 2 构建。
- App Store 构建。
