# Monitor 电源卡片

本文记录 Monitor 页电源卡片的三段式结构。
任务来源是 #135。

## 1. 三段式结构

| 段 | 职责 | 折叠态 | 展开态 |
| --- | --- | --- | --- |
| 第一段：主数值锚点 | 识别供电状态与电量 | 显示 | 保留在卡片 |
| 第二段：Sparkline 趋势线 | 显示最近 60 秒功耗与温度 | 显示 | 保留在卡片 |
| 第三段：可展开详情区 | 按需查看细粒度数据和 Power 设置 | 显示入口 | 打开浮层 |

卡片默认收起。
点击 Power 或 Screen 卡片打开或关闭统一的「屏幕与电源」浮层。
浮层宽度为 `460` 点，默认高度为 `504` 点。标题、导航和底部操作固定，页面内容单独滚动。
浮层不改变卡片网格尺寸。
浮层打开期间，工作台保持展开。最后一个详情浮层关闭后，工作台恢复普通的指针移出收起规则。

## 2. 供电状态

| 状态 | 判定 | 图标 | 文案 | 颜色 |
| --- | --- | --- | --- | --- |
| 电池供电 | 未接通适配器 | 电池图标；按电量换填充档位 | 电池供电 | 常规色；低于 20% 时用错误色 |
| 充电中 | 接通适配器；电量未满 | 插头与闪电 | 充电中 | 成功色 |
| 已接通电源 | 接通适配器；电量已满或未报告充电 | 静态插头 | 已接通电源 | 成功色 |

图标形态不同。颜色不是唯一提示。
开启“减少动态效果”后，充电闪电不再脉动。

## 3. 数据

| 数据 | 来源 | 换算 | 刷新 |
| --- | --- | --- | --- |
| 电量 | IOPS 的 `Current Capacity` 与 `Max Capacity` | 总剩余容量除以总最大容量 | 1 秒 |
| 温度 | `AppleSmartBattery` 或电池包的 `BatteryData.Temperature` | 原始值除以 100；多电池取最高值 | 1 秒 |
| 功耗 | 适配器用 `PowerTelemetryData.SystemLoad`，缺失时用 `SystemPowerIn`；电池用 `BatteryPower`，缺失时用 `Amperage × Voltage` | 从 `mW` 换算到 `W` | 1 秒 |
| 预计可使用时间 | 电池剩余容量除以近 10 个功耗样本的平均值 | `Wh` 除以 `W` | 10 秒以内 |
| 耗电 Top3 | `proc_pid_rusage` 的 `ri_energy_nj` | 按分钟桶保留 60 分钟；`3.6e9 nJ = 1 mWh` | 10 秒 |
| 充电功率 | `ChargerData.ChargingCurrent × ChargingVoltage` | 从 `mW` 换算到 `W` | 1 秒 |
| 预计充满 | IOPS 的 `Time to Full Charge` | 分钟换算为时长 | 10 秒以内 |
| 电池健康度 | `FullChargeCapacity / DesignCapacity` | 百分比 | 10 秒以内 |

应用分组先看可执行文件所在的 `.app` 包。
同一应用包内的 helper 进程合并到同一个应用。
无法归入应用包的进程保留为独立条目。

## 4. 折叠态

折叠态沿用其他 Monitor 指标卡片的内容结构。

| 区域 | 内容 |
| --- | --- |
| 主数值 | 电量环形图；中心显示百分比 |
| 趋势 | 最近 60 个一秒样本的功耗和温度曲线 |
| 环形图右侧 | 状态、已启用的充电上限、功耗和温度。出现异常时优先显示警告 |
| 展开入口 | 整卡点击，右上角箭头指示展开状态 |

趋势区直接绘制在卡片背景上。
趋势区不套独立的内嵌面板。
状态、功耗和温度各显示一次，图形和读数共用颜色。
充电动效位于电量环形的右下角。

趋势图使用最近 60 个一秒样本。
温度缺失时只画功耗线。
样本少于 2 个时显示“数据积累中”。

功耗与温度共用采样位置，分别换算纵轴。某一项缺测时，该曲线在对应位置断开，另一项保留真实读数。缺测值不参加每分钟均值计算。

## 5. 展开详情

电源和屏幕共用 `ScreenPowerControlPanel`。电源卡优先进入电池页。屏幕卡按当前开合盖状态进入对应的规则页，状态未知时进入开盖页。工作台搜索可直接打开所选页面。

| 页面 | 首要任务 | 其他内容 |
| --- | --- | --- |
| 电池 | 查看电量和系统目标，设置充电上限 | 恢复阈值、主动放电、恢复系统默认 |
| 开盖时 | 选择保持唤醒类型和时长，开始或结束会话 | 接电及电池规则、高级安全、当前状态 |
| 合盖时 | 设置合盖行为、时长和屏幕模式 | 外接屏暂停、系统限制、当前状态 |
| 最近活动 | 直接浏览最近 24 小时的事件 | 时间、图标和事件说明 |

底部固定提供睡眠保护开关、立即关闭显示器和打开显示器设置。温度和外部睡眠冲突警告跨页可见。开盖与合盖页的「当前状态」显示实际生效原因，展开后可查看开合盖状态、供电来源、外接屏和安全护栏。

## 5.1 充电上限控制

电池页仅在有电池且运行时提供充电控制能力时显示。圆环与数字表示实测电量，旁边显示当前供电、充电状态、系统已登记的目标和恢复阈值。
滑杆与步进器编辑同一个草稿。切换页面保留未提交的选择，关闭浮层不会写入系统。点击应用或启用才提交新上限，恢复按钮单独执行系统恢复。
参考 [Apple HIG 的 Sliders 指南](https://developer.apple.com/design/human-interface-guidelines/sliders)，滑杆标明两端范围，当前选择显示精确百分比，键盘和读屏沿用系统滑杆语义。

| 项目 | 规范 |
| --- | --- |
| 新配置默认值 | 启用；上限 `70%` |
| 范围 | `40%` 到 `100%` |
| 步长 | `5%` |
| 上限选择 | 全宽原生滑杆；可选 `40%`、`45%`、`50%` 直到 `100%` |
| 当前目标 | 显示 macOS 当前登记的充电目标 |
| 恢复阈值 | 显示 `上限 - 5%`，最低为 `35%` |
| 主动放电 | 本段内的显式开关；默认关闭 |
| 应用 | 原生 bordered 按钮应用上限并保存本机配置 |
| 恢复默认 | 调用 helper 恢复原系统策略 |

已有配置保留显式保存的开关和上限。
新配置或缺少充电上限键的旧配置使用启用状态和 `70%`。
helper 可用后，Covio 按该默认意图对齐系统目标。

状态文案必须同时使用图标和文字。
Covio 系统支持不可用时显示能力级提示。
提示引导用户重新安装或升级 Covio，不显示独立 helper 入口。
设备不支持 MCL 时显示“当前设备不支持充电上限”。
“已暂停充电”不得显示成“旁路供电”。

早期记录曾观察到 macOS `27.0.1` build `26A434` 通过 root `defaults` 注册 `70%`。
2026-10-22 复测没有稳定复现 powerd 目标。
`70%` 仍需下一次电量 `1%` 步进后的 powerd 回读确认。
`80%` 到 `100%` 使用原生 `PowerUI`。
`40%` 到 `79%` 使用直接偏好路径。

主动放电开启且电量高于上限时，helper 把系统目标写为上限。
macOS 负责让电池放电到上限。
电量到达上限时，helper 释放 `CHIE`，包括正在纠正系统目标时。
主动放电开关不改变恢复充电阈值。接通适配器且上限为 `45%` 时，电量回落至 `41%–44%` 仅保持，降到 `40%` 或更低时开始充电，回升经过 `41%–44%` 时继续充至 `45%`。
`100%` 档位释放 MCL，由系统管理充电。
主动放电关闭时，目标保持当前电量，系统不主动放电。
macOS 校准接管（例如 `chargingtofulloverride` 生效）期间，只要已接通适配器、电量高于上限且主动放电开启，仍继续主动放电并纠偏目标。
未接通适配器时显示 `unplugged`，优先于 `calibration`。
系统热保护优先于主动放电；进入 `systemProtection` 时必须释放 `CHIE`。
关闭主动放电后，powerd 可能延迟停止电池电流。
电流归零前，UI 显示“正在停止放电”。
主动放电使用 MCL 保存上限，并使用 SMC `CHIE=0x08` 强制使用电池。
停止主动放电时必须恢复 `CHIE=0x00`。
首版不写其他 SMC 键。
开启主动放电时，开关标签下必须显示电池循环增加的警告。
powerd 回退目标时，helper 等待一个短观察窗口。
观察窗口结束后目标仍不一致时，helper 执行 `目标+1` 再写回目标。
纠偏不能因为电池仍在充电而无限等待。
纠偏最多每 `120` 秒执行一次。
“当前目标”必须显示 powerd 回读值，不能显示尚未生效的请求值。

### 5.1.1 状态映射

| helper 阶段 | UI 文案 |
| --- | --- |
| `applying` | 正在应用充电上限 |
| `discharging` | 正在放电至上限 |
| `stoppingDischarge` | 正在停止放电 |
| `charging` | 充电中 |
| `holding` | 已暂停充电 |
| `sailing` | 保持当前电量 |
| `aboveLimit` | 高于上限 |
| `full` | 已充满 |
| `bypassEngaged=true` | 旁路供电 |
| `calibration` | 校准中 |
| `systemProtection` | 系统保护中 |
| `conflict` | 系统策略冲突 |
| `unplugged` | 请接通电源适配器 |
| `unsupported` | 当前设备不支持充电上限 |
| `error` | 充电上限错误 |

电池页可见时，每 `5` 秒刷新一次 helper 状态。
刷新不改变浮层尺寸。

## 6. 交互与状态保持

- 点击卡片打开或关闭详情。
- 聚焦卡片后，按 Enter 打开或关闭详情。
- 聚焦卡片后，按 Space 使用系统按钮行为。
- 表单内的系统控件支持键盘焦点、标准键盘操作和读屏。
- 关闭浮层后，Hub 恢复普通自动收起规则。
- Section 标题使用辅助功能标题语义；摘要指标合并为单个读屏条目。
- 滑杆、步进器、开关和按钮都有可见标签或无障碍名称。
- 展开状态写入本机 `UserDefaults`。
- 页面重新出现时，按上次展开状态恢复浮层。
- 展开与收起时，chevron 旋转 220 毫秒。
- 其他卡片位置不变。

## 7. 异常

| 情况 | 行为 |
| --- | --- |
| 电量读取失败 | 电量显示 `—`；卡片显示“部分读数不可用” |
| 温度读取失败 | 温度显示 `—` |
| 功耗读取失败 | 功耗显示 `—` |
| Top3 无数据 | 保留区块标题；正文显示“暂无数据” |
| 历史数据不足 | 显示已有曲线；提示“数据积累中” |
| 无电池设备 | 隐藏电量、温度、预计时间、充电上限与充电信息；保留功耗、历史和 Top3 |
| Covio 系统支持不可用 | 充电上限控件禁用；显示能力级提示；不提供设备级安装或修复入口 |
| MCL 不支持 | 充电上限控件禁用；显示不支持原因 |
| 充电上限写入失败 | 保留标题；显示错误和恢复入口 |
| 电量低于 20% | 电量用错误色；显示“电量低”和警告图标 |
| 电量低于 5% | 电量用错误色；显示“电量极低”和警告图标 |
| 电池温度达到 45.0 ℃ | 温度用错误色；显示“电池温度高”和温度图标 |

单个读数失败不阻塞其他读数。

## 8. 隐私与开销

采样只在 Monitor 页可见时运行。
电源数据每秒读取。
进程扫描每 10 秒一次。
供电事件只保存在本机。
卡片不读取序列号，不申请权限，不上传数据。

## 9. 屏幕与电源

电池页同时显示实测电量、系统目标与恢复阈值，底部保留锁定位置的屏幕操作。
截图使用示例数据，渲染环境为 MacBookPro18,2 和 macOS 27.0.1，日期为 2026-12-29。

| 外观 | 调整前 | 调整后 |
| --- | --- | --- |
| 浅色 | ![屏幕与电源 · 浅色 · 调整前](previews/832-monitor-power-light-before-1.png) | ![屏幕与电源 · 浅色 · 调整后](previews/832-monitor-power-light-after-1.png) |
| 深色 | ![屏幕与电源 · 深色 · 调整前](previews/832-monitor-power-dark-before-1.png) | ![屏幕与电源 · 深色 · 调整后](previews/832-monitor-power-dark-after-1.png) |

### 历史视觉（#816）

以下截图在 macOS 27.0.1 / Apple Silicon 上使用测试数据渲染。

| 亮色 Before | 亮色 After |
| --- | --- |
| ![Power popover light before](previews/816-monitor-power-popover-light-before.png) | ![Power popover light after](previews/816-monitor-power-popover-light-after.png) |

| 深色 Before | 深色 After |
| --- | --- |
| ![Power popover dark before](previews/816-monitor-power-popover-dark-before.png) | ![Power popover dark after](previews/816-monitor-power-popover-dark-after.png) |

英文：

| Before | After |
| --- | --- |
| ![Power popover English before](previews/816-monitor-power-popover-en-before.png) | ![Power popover English after](previews/816-monitor-power-popover-en-after.png) |

只读回退表单：

| 亮色 Before | 亮色 After | 深色 Before | 深色 After |
| --- | --- | --- | --- |
| ![Power detail light before](previews/816-monitor-power-detail-light-before.png) | ![Power detail light after](previews/816-monitor-power-detail-light-after.png) | ![Power detail dark before](previews/816-monitor-power-detail-dark-before.png) | ![Power detail dark after](previews/816-monitor-power-detail-dark-after.png) |

## 10. 历史预览

以下截图来自重构前的卡片式浮层，仅用于对照。

Power card 第三段浮层的 `电源` 页：

![Power card popover light](previews/434-power-card-popover-light-after-4.png)

![Power card popover dark](previews/434-power-card-popover-dark-after-4.png)

英文界面：

![Power card popover English](previews/434-power-card-popover-english-after-4.png)

浅色折叠态：

![浅色折叠态电源卡片](previews/404-monitor-battery-card-light.png)

深色折叠态：

![深色折叠态电源卡片](previews/404-monitor-battery-card-dark.png)

浅色详情态：

![浅色展开态电源详情](previews/135-monitor-power-card-detail-light.png)

深色详情态：

![深色展开态电源详情](previews/135-monitor-power-card-detail-dark.png)

截图使用真机电源数据。
详情中的进程名、能耗与占比来自截取时点的 60 分钟窗口。

充电上限详情：

![充电上限详情](previews/158-monitor-power-detail-charge-limit.png)

深色充电上限详情：

![深色充电上限详情](previews/158-monitor-power-detail-charge-limit-dark.png)
