# Covio 0.7.0-internal.39

Covio 0.7.0-internal.39 是内测版。
本版将 Monitor 下 Power、Screen 与 Fan 的 popover 统一为紧凑 grouped form。
本版补回充电上限设置入口，可直接设置 45% 等 5% 步进目标并查看恢复阈值。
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

## 从 0.7.0-internal.38 到 0.7.0-internal.39 的变化

- Monitor 的 Power、Screen 与 Fan popover 统一为 Apple HIG 风格的紧凑 grouped form，宽度固定为 460 点，高度限制在 420–660 点并支持内部滚动。
- Power 与 Screen 共用 Screen & Power 表单，补回 40%–100%（步长 5%，包含 45%）充电上限、恢复阈值、主动放电、应用与恢复操作。
- Fan 表单按 Readings、Strategy、Temperature curve、Advanced settings 与 Manual RPM 分组，使用原生 Picker、Toggle、Slider、Button、TextField 与 DisclosureGroup。
- 移除 popover 内的嵌套卡片、重复 Liquid Glass 与旧卡片式电源 UI；无运行时模型时也使用只读 grouped form。
- 修正 UpdaterCoordinatorTests 对产品版本的硬编码，使当前 `0.7.0` 主干的全量 macOS 测试可通过。

## 验证

- `PATH="/opt/homebrew/bin:$PATH" COVIO_SIGN_IDENTITY=none bash scripts/test-all.sh` 本机通过：Rust、Windows/Compose、macOS XCTest、iOS Simulator、安装事务与 helper 全部通过。
- macOS SwiftUI XCTest：1151 个通过，3 个跳过，0 失败。
- iOS Simulator XCTest：4 个通过，0 失败。
- 真机复核 Monitor 的 Power/Screen/Fan popover，覆盖亮色、深色、英文、系统/手动/传感器风扇模式与只读回退。
- 本机事务安装与 helper 握手在发布打包阶段复验。

## 安装

### macOS

1. 下载 `Covio-0.7.0-internal.39.pkg`。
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
