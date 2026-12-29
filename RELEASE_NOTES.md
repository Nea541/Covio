# Covio 0.7.0-internal.41

Covio 0.7.0-internal.41 是内测版。
本版修复 Workbench 顶部导航在滚动时与内容重叠，以及充电上限下调到 45% 后无法稳定维持的问题。
本版继续复用稳定的发布构建工作树与 Xcode / Swift Package 缓存，减少后续内测发布的重复构建耗时。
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

## 从 0.7.0-internal.40 到 0.7.0-internal.41 的变化

- 修复 Workbench 滚动时顶部导航栏与内容重叠的问题：迁移到系统顶部安全区栏，启用柔和滚动边缘效果，并增加随滚动位置自适应的材质遮罩；开启“降低透明度”时回退为不透明表面。
- 修复充电上限下调后无法稳定维持在 45% 的问题：先等待 powerd 确认新的充电目标，再启动 `SMC CHIE` 主动放电；`CHIE` 开启期间不再把 `pmset` 暂时隐藏目标误判为回退并反复写入中间目标，避免 `45% → 47% → 45%` 循环。
- 发布准备流程同步提交生成的 Compose release identity，保持 macOS、Compose 与发布清单中的版本一致。

## 验证

- `bash scripts/test-all.sh` 在发布候选上通过：Rust、Windows、Compose、macOS、iOS、安装事务与 helper 全部通过。
- macOS SwiftUI XCTest：1162 个通过，3 个跳过，0 失败（macOS 27.0.1 build 26A434，Apple Silicon arm64）。
- iOS Simulator XCTest：4 个通过，0 失败。
- `ChargeLimitRuntimeTests`：36 个通过，0 失败，覆盖旧目标收敛、`CHIE` 隐藏目标以及到达上限后不重新触发主动放电。
- Workbench 顶部遮罩已记录亮色和深色 Before/After（见 PR #828）。
- 本版继续使用 `0.7.0` 产品版本和 `41` 构建号，发布制品由 `scripts/covio release draft` 从主分支合并提交构建并校验。
