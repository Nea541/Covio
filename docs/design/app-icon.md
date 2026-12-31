# Perch 应用图标

| 项目 | 内容 |
| --- | --- |
| 文档版本 | `1.1` |
| 状态 | 已实现 |
| 日期 | `2026-12-31` |
| 适用范围 | macOS 应用图标，以及派生到 Windows 与 guide 的图标 |
| 主图 | `assets/Covio.png` |
| 生成脚本 | `scripts/generate-app-icon.swift` |
| 需求来源 | [#844](https://github.com/Nea541/Covio/issues/844) |

图标从 Perch 的名字出发重新设计：一枚金色羽叶当栖枝，一只金色玻璃小鸟栖在叶柄上，不沿用 Covio 时代的岛与吊卡图形，也不加底板、额外栖木或面板。

## 1. 构图

- 整体是一枚斜向的金色褶皱玻璃羽叶：叶尖朝右上，叶柄伸向左下；一只金色玻璃小鸟站在叶柄上，位于画面左侧，头朝右对着叶面。
- 小鸟圆身小头，橙色尖喙，深色圆眼带一点高光；胸腹是香槟金到琥珀橙的玻璃渐变，胸口有一处明亮高光。
- 鸟身侧面叠着一片人字纹褶皱的金色翅膀，身后展开一扇人字纹尾羽。
- 叶面分左右两片：左片是琥珀橙，右片是香槟金；中脉是一道明亮微弯的金线，从叶柄贯穿到叶尖。
- 每片叶面有斜向的人字纹褶皱，叶缘带缺口；几道缺口裂成透空的细缝，能透出背后的底色。
- 叶柄在鸟脚下加粗成一段圆头金色短枝：鸟腿在枝后，脚趾搭在枝前，叶柄末端从脚下探出一截。
- 光感来自玻璃的折射与内发光：叶面中央偏下透出暖光，鸟身与叶面都有菲涅尔反射和高光；整个图形下方有一圈柔和投影，浅色背景上也能浮起来。

## 2. 资产

| 资产 | 路径 |
| --- | --- |
| 1024 px 主图 | `assets/Covio.png` |
| macOS 图标集 | `assets/Covio.iconset` |
| macOS 图标 | `macosApp/src/Covio.icns` |
| Windows 图标 | `assets/windows/Covio.ico` |
| guide favicon | `guide/public/favicon.svg` |

`assets/Covio.png` 是 1024×1024 RGBA 的主图，也是唯一源文件。修改主图后运行：

```sh
swift scripts/generate-app-icon.swift
```

脚本从主图重新生成 macOS 图标集与 icns、Windows ICO，不修改主图本身。
`guide/public/favicon.svg` 把主图裁成正方形并缩小后以 PNG 数据内嵌，单独维护。

## 3. 约束

- 32 px 下仍能读出小鸟与羽叶两个轮廓，16 px 下仍能读出左鸟右叶的金色整体轮廓；鸟眼、喙、褶皱与裂缝作为次级细节。
- 图标是透明背景的独立图形，小鸟站在叶柄上，不添加底板、额外栖木或工作台面板。
- 图标文件名继续使用 `Covio.icns`，与 `CFBundleIconFile` 和现有安装路径兼容。
- 菜单栏玻璃吊卡图标 `CovioStatusIcon` 保持不变。

## 4. 预览

![Perch 应用图标预览](previews/844-perch-icon-1.png)
