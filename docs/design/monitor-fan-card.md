# Monitor 风扇卡片

本文定义 Monitor 页风扇卡片的结构、控制行为和故障边界。
多点曲线参考 [MacFanControl](https://github.com/skydeadpeng/MacFanControl)。
自动、手动和同步控制参考 [Stats](https://github.com/exelban/stats)。

## 1. 目标

风扇卡片有四个目标。

1. 用户不用打开其他应用就能看到风扇使用率、控制温度和风扇转速。
2. 用户能使用系统策略或四档共享风扇曲线策略。
3. 用户能选择参与控制温度的 SMC 传感器。
4. Covio 退出、崩溃或丢失 helper 租约后，系统风扇控制自动恢复。

## 2. 预览

### #816 当前紧凑表单

以下截图在 macOS 27.0.1 / Apple Silicon 上使用测试数据渲染。

| 亮色 Before | 亮色 After |
| --- | --- |
| ![Fan curve light before](previews/816-monitor-fan-curve-light-before.png) | ![Fan curve light after](previews/816-monitor-fan-curve-light-after.png) |

| 深色 Before | 深色 After |
| --- | --- |
| ![Fan curve dark before](previews/816-monitor-fan-curve-dark-before.png) | ![Fan curve dark after](previews/816-monitor-fan-curve-dark-after.png) |

英文曲线：

![Fan curve English after](previews/816-monitor-fan-curve-en-after.png)

手动模式与系统控制：

| 手动模式 Before | 手动模式 After | 系统控制 Before | 系统控制 After |
| --- | --- | --- | --- |
| ![Fan manual light before](previews/816-monitor-fan-manual-light-before.png) | ![Fan manual light after](previews/816-monitor-fan-manual-light-after.png) | ![Fan system light before](previews/816-monitor-fan-system-light-before.png) | ![Fan system light after](previews/816-monitor-fan-system-light-after.png) |

高级传感器：

![Fan sensors light after](previews/816-monitor-fan-sensors-light-after.png)

### 历史预览

下方弹层截图来自重构前历史证据。

| 亮色 | 深色 |
| --- | --- |
| ![风扇卡片亮色](previews/528-fan-card-light-after-1.png) | ![风扇卡片深色](previews/528-fan-card-dark-after-1.png) |
| ![风扇卡片亮色](previews/313-monitor-fan-card-light-1.png) | ![风扇卡片深色](previews/313-monitor-fan-card-dark-1.png) |
| ![风扇 popover 亮色](previews/313-monitor-fan-popover-light-1.png) | ![风扇 popover 深色](previews/313-monitor-fan-popover-dark-1.png) |
| ![多点曲线亮色](previews/333-fan-multipoint-curve-light-after-2.png) | ![多点曲线深色](previews/333-fan-multipoint-curve-dark-after-2.png) |
| ![手动同步亮色](previews/362-fan-manual-sync-light-after-1.png) | ![手动同步深色](previews/362-fan-manual-sync-dark-after-1.png) |
| ![手动风扇模式亮色](previews/366-fan-manual-stats-light-after-1.png) | ![手动风扇模式深色](previews/366-fan-manual-stats-dark-after-1.png) |
| ![分层玻璃 popover 亮色](previews/441-fan-popover-light-after-3.png) | ![分层玻璃 popover 深色](previews/441-fan-popover-dark-after-3.png) |
| ![温度来源规则亮色](previews/474-monitor-fan-temperature-rules-light-after-4.png) | ![温度来源规则深色](previews/474-monitor-fan-temperature-rules-dark-after-4.png) |
| ![接管恢复亮色](previews/491-fan-takeover-light-after-1.png) | ![接管恢复深色](previews/491-fan-takeover-dark-after-1.png) |
| ![系统控制亮色](previews/491-fan-system-control-light-after-1.png) | ![系统控制深色](previews/491-fan-system-control-dark-after-1.png) |
| ![高级设置亮色](previews/491-fan-takeover-advanced-light-after-1.png) | ![高级设置深色](previews/491-fan-takeover-advanced-dark-after-1.png) |
| ![插电与电池曲线亮色](previews/334-fan-power-curves-light-after-2.png) | ![插电与电池曲线深色](previews/334-fan-power-curves-dark-after-2.png) |
| ![传感器名称筛选亮色](previews/338-fan-sensors-light-after-4.png) | ![传感器名称筛选深色](previews/338-fan-sensors-dark-after-4.png) |

状态灯有三种视觉状态。三种状态不使用可见文字。

| Covio 已接管 | 正在接管 | 系统控制 |
| --- | --- | --- |
| ![Covio 已接管](previews/528-fan-card-light-after-1.png) | ![正在接管](previews/528-fan-card-applying-light-after-1.png) | ![系统控制](previews/528-fan-card-system-control-light-after-1.png) |

风扇卡片使用 `.clear` Liquid Glass。
卡片玻璃启用交互反馈。
详情入口使用原生 Liquid Glass 按钮。

## 3. 三段式结构

| 段 | 折叠态 | 展开态 |
| --- | --- | --- |
| 主数值 | 风扇使用率环和控制状态灯 | 保留 |
| 趋势 | 控制目标温度的历史线 | 保留 |
| 详情 | 每台风扇的使用率、当前 RPM 和目标 RPM | 保留 |
| 详情入口 | 显示「风扇控制」和 chevron | 打开固定尺寸 popover |

风扇使用率取每台风扇 `当前 RPM ÷ 最高 RPM` 的最大值。
计算结果限制在 `0%` 到 `100%`。
标题区状态灯不显示可见文字。
绿色实心点表示 Covio 已接管。
琥珀色虚线环表示正在接管。
中性色空心圆表示系统控制。
状态灯保留 VoiceOver 标签和值。

popover 不改变卡片高度，也不移动网格。
popover 打开期间，工作台保持展开。最后一个 popover 关闭后，工作台恢复普通的指针移出收起规则。
风扇数量为 0 时，页面不显示风扇卡片。

## 4. 数据

| 数据 | 来源 | 刷新 |
| --- | --- | --- |
| 温度传感器 | AppleSMC 的 `T` 键 | 最多每 2 秒 |
| 风扇当前转速 | `F%dAc` | 最多每 2 秒 |
| 风扇目标转速 | `F%dTg` | 最多每 2 秒 |
| 风扇最小和最大转速 | `F%dMn`、`F%dMx` | 最多每 2 秒 |
| 控制温度 | 已启用温度来源的最热读数；没有来源时使用已选传感器最大值 | 跟随采样 |
| 风扇使用率 | 每台风扇当前转速除以最高转速，取最大值 | 跟随采样 |

SMC 键只在读取器初始化时枚举一次。
后续采样使用缓存键表，不反复扫描全部 SMC 键。

## 5. popover

popover 与 Power、Screen 使用同一套紧凑 grouped `Form`。
固定宽度 `460` 点，高度限制在 `420` 到 `660` 点之间，并随内容滚动。
头部固定，显示图标、标题、当前控温摘要和 `28 × 28` 点关闭按钮。
popover 外壳使用系统原生材质。
表单内容不再嵌套额外卡片，也不在内容层重复应用 Liquid Glass。
配置项使用原生 `Picker`、`Toggle`、`Slider`、`Button`、`TextField` 和 `DisclosureGroup`。
长说明放在 Section footer 或 `.help` 中。
错误和警告使用图标加文字，不只依赖颜色。

表单按以下顺序组织。

| Section | 内容 |
| --- | --- |
| Readings | 每台风扇的当前使用率、RPM 和进度条；当前控制温度；helper 提示 footer |
| Strategy | 五档分段策略选择；接管状态与「交回 macOS」；安全说明 footer |
| Temperature curve | Swift Charts 曲线、原生控制点菜单与增删按钮、图例、精确调节 |
| Advanced settings | 默认收起；控制传感器筛选和 checkbox 列表 |
| Manual RPM | 仅手动模式显示；同步开关、全速与恢复自动曲线、每台风扇模式和滑杆 |

读数区每台风扇使用一个原生表单行。左侧显示名称和目标 RPM，中间用系统线性进度条表示使用率，右侧显示当前 RPM 和百分比。VoiceOver 将整行作为一个读数朗读。
两台风扇使用「左风扇」和「右风扇」。
其他数量使用「风扇 N」。

策略区优先使用五档分段选择器。手动模式增加第六项。参考 [Apple HIG 的 Segmented controls 指南](https://developer.apple.com/design/human-interface-guidelines/segmented-controls)，选项不能完整显示时改用原生菜单，两种控件绑定同一策略。
曲线编辑区仅保留「温控曲线」分组标题。修改预设后，恢复预设按钮与控制点增删操作位于同一行，图标按钮提供帮助提示和辅助功能名称。

| 策略 | 行为 |
| --- | --- |
| 系统 | 交还 macOS 控制 |
| 安静 | 使用低风量内置曲线 |
| 编译 | 使用较早提速的内置曲线 |
| 持续 | 使用较高风量的内置曲线 |
| 自定义 | 使用用户曲线 |

接管状态行右侧显示「交回 macOS」。
点击后停止曲线控制。
系统策略不持有风扇，也不写入目标转速。
系统控制说明放在 Strategy footer；接管时 footer 显示写入硬件行为的警告。

非系统策略共用一条温度到风量百分比的曲线。
曲线的横轴是温度。
纵轴是风扇最高转速的百分比。
两台风扇使用同一条百分比曲线。
每台风扇写入前，百分比按自身 `Mn` 和 `Mx` 换算为 RPM。

曲线使用 SwiftUI 和 Apple Swift Charts。

| 项目 | 规范 |
| --- | --- |
| 图表组件 | `Chart`、`AreaMark`、`LineMark`、`PointMark`、`RuleMark` |
| 拖动 | `chartOverlay` + `ChartProxy` |
| 控制点数量 | 2 到 8 |
| 温度范围 | 40 °C 到 100 °C，步长 1 °C |
| 风量范围 | 0% 到 100%，步长 1% |
| 当前风量 | 所有可用风扇使用率的最高值 |
| 控制点选择 | 原生菜单 `Picker` |
| 增删控制点 | 原生 bordered 按钮 |
| 精确编辑 | 原生 `Slider` |

拖动节点时只更新本地草稿。
松手时一次提交并持久化。
节点不能越过相邻节点。

图表同时显示以下信息。

- 实线表示当前预设曲线。
- 空心节点表示可编辑控制点。
- 虚线表示当前控制温度。
- 小圆点表示当前温度下的预设目标风量。
- 双层圆点表示当前实际风量。
- 填充区域表示预设风量范围。

图例显示「实线：预设风量」和当前实际百分比。
用户可以从图判断预设请求和实际风量是否一致。

内置预设使用以下默认控制点。
用户拖动节点后，Covio 保存同名覆盖曲线。
「恢复预设」删除覆盖并恢复默认点。

| 策略 | 默认控制点 |
| --- | --- |
| 安静 | `40°C → 12%`、`55°C → 20%`、`70°C → 35%`、`85°C → 55%`、`95°C → 75%` |
| 编译 | `40°C → 20%`、`55°C → 35%`、`70°C → 55%`、`85°C → 78%`、`95°C → 95%` |
| 持续 | `40°C → 28%`、`55°C → 42%`、`70°C → 58%`、`85°C → 75%`、`95°C → 90%` |
| 自定义 | `40°C → 15%`、`55°C → 30%`、`70°C → 50%`、`90°C → 68%` |

自定义曲线默认保存 4 个节点。
用户可以增加或删除节点。
每个策略至少保留 2 个节点。

旧版按风扇保存 RPM 曲线。
旧配置打开 popover 后，Covio 把第一台风扇的 RPM 曲线换算为共享百分比曲线。
换算结果保存到「自定义」策略。
旧版手动模式保留兼容读取。
旧版手动模式不再出现在正常策略选择流程中。

高级区默认折叠。
高级区提供控制传感器列表。
传感器列表支持按名称或键名筛选。
控制温度取已选传感器中的最高值。

控制温度下降不超过 1.5 °C 时保留前一控制温度。
温度上升立即生效。
此规则减少阈值附近的转速抖动。

接管状态下，Covio 显示「交回 macOS」。
Covio 退出、崩溃或 helper 租约过期后，系统自动恢复风扇控制。
连续 3 次写入失败后，helper 恢复系统控制。

## 6. Helper 与安全

风扇写入走 Covio 唯一的全局 root helper。
Covio 不安装 MacFanControl 的第二个守护进程。
UI 不提供 helper 的独立安装、版本或修复入口。

```text
Covio UI
  -> helper socket
  -> FanControlRuntime
  -> AppleSMC
  -> fan hardware

Covio UI --每 5 秒续租--> FanControlRuntime
FanControlRuntime --20 秒无续租--> 恢复系统控制
```

曲线和手动模式每秒执行一次控制循环。
系统自动模式不启动控制循环。
连续 3 次写入失败时，helper 停止控制并恢复系统风扇模式。

以下操作会恢复系统控制。

- 用户点击「恢复系统控制」。
- 用户关闭风扇控制。
- Covio 正常退出。
- Covio 崩溃或 helper 租约过期。
- helper 收到终止信号。
- 用户卸载 helper。

Apple Silicon 使用 `F%dMd` 和 `F%dTg`。
Intel 使用 `F%dTg`，并用 `FS! ` 位掩码切换模式。
写入前记录原模式或原最小转速，恢复时写回。

## 7. 故障状态

| 状态 | 卡片表现 | 可用动作 |
| --- | --- | --- |
| 没有风扇 | 不显示卡片 | 无 |
| SMC 读取失败 | 不显示卡片 | 无 |
| Covio 系统支持不可用 | 显示读数；详情区显示能力级提示 | 重新安装 Covio |
| 系统支持版本不匹配 | 显示读数；详情区显示能力级提示 | 升级 Covio |
| 系统支持未运行 | 显示读数；详情区显示能力级提示 | 重新打开 Covio |
| 写入失败 | 恢复系统控制并显示错误 | 重试 |

读数失败不得显示 0。
未知值显示 `—`。

## 8. 无障碍

- 卡片详情入口使用按钮语义。
- 卡片状态灯同时使用颜色和不同圆点形态。
- 读屏为状态灯提供状态文字。
- 所有开关有可见标签和读屏标签。
- 关闭按钮命中区为 `28 × 28` 点；其他原生控件使用 macOS 默认或 small 尺寸，命中区不小于 `20` 点。
- popover 的焦点顺序与视觉顺序一致。
- 曲线图表提供可读的完整控制点摘要。
- 控制点通过原生菜单选择，并用原生滑杆编辑温度与风扇百分比。
- 趋势线不承载唯一信息；数值在折叠态和详情区同时可读。

## 9. 范围外

- 不实现高温通知。
- 不接管 MacFanControl 的开机自启和诊断包。
- 不引入 MacFanControl 的应用图标或文案品牌。

## 10. 依据

- 需求来源：[#313](https://github.com/wyz541/kmp-Covio/issues/313)
- 卡片对齐与状态灯：[#528](https://github.com/wyz541/kmp-Covio/issues/528)
- SMC 设备的底层读写：MacFanControl `d26184f`，MIT 许可
- 风扇模式、目标转速、恢复和睡眠逻辑：Stats `7d3f70d`，MIT 许可
- 自动模式与同步控制：Stats `7d3f70d`，MIT 许可
- 现有监控页：`macosApp/src/Hub/Monitor/MonitorTabView.swift`
- 现有快照：`macosApp/src/Hub/Monitor/MonitorSnapshot.swift`
- 功耗卡片三段式规范：[monitor-power-card.md](monitor-power-card.md)
