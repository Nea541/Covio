# Covio 0.7.0-internal.44

**Perch**

Everything within reach.

一切，触手可及。

工作台现在从屏幕顶部中央向下展开，收起时沿原路返回。

## 从 0.7.0-internal.43 到 0.7.0-internal.44 的变化

- 唤起工作台时，Liquid Glass 浮层从顶部触发区向两侧舒展，再向下逐步露出工具。文字和控件保持原有大小。
- 在工作台收起途中再次打开，动画会从当前位置继续。
- 开启“减少动态效果”后，工作台只淡入淡出。开启“降低透明度”或“增强对比度”后，使用不透明背景。

## 安装

支持 macOS 26 或更高版本的 Apple Silicon Mac。提供 DMG、事务安装 PKG、App ZIP 和自动更新包。默认安装包不含模型权重。

从 0.0.2.3 或更早版本升级，请先使用事务安装 PKG。使用 0.7.0-internal.32 或 .33 的用户请先手动安装 .34 的 PKG。

## 验证

在 Apple Silicon Mac 上验证了浅色和深色外观、首次展开、收起途中重新打开，以及“减少动态效果”。详见 [#841](https://github.com/Nea541/Covio/pull/841)。
