# Covio 0.7.0-internal.45

**Perch**

Everything within reach.

一切，触手可及。

新的应用图标是一枚金色羽叶和栖在叶柄上的金色玻璃小鸟。

## 从 0.7.0-internal.44 到 0.7.0-internal.45 的变化

- 重做 Perch 应用图标：透明背景上，一只金色玻璃小鸟停在当栖枝的金色羽叶叶柄上。Dock、Finder、Windows 安装包和指南页的图标一起换成新图形。
- 菜单栏图标保持不变，仍是玻璃吊卡。

## 安装

支持 macOS 26 或更高版本的 Apple Silicon Mac。提供 DMG、事务安装 PKG、App ZIP 和自动更新包。默认安装包不含模型权重。

从 0.0.2.3 或更早版本升级，请先使用事务安装 PKG。使用 0.7.0-internal.32 或 .33 的用户请先手动安装 .34 的 PKG。

## 验证

在 Apple Silicon Mac 上按明暗外观检查了 400 / 128 / 64 / 32 / 16 px 的图标渲染，测试构建的 `Covio.icns` 与新图标一致，`bash scripts/test-all.sh` 全部通过。详见 [#845](https://github.com/Nea541/Covio/pull/845)。
