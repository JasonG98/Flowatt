# Flowatt · 系统架构设计

实施版 v0.2 · 2026-10-29 · 配套文档：需求文档、数据源与硬件接口规格、开发规范、Agent 开发指南。实施差异以 [ADR 001](adr/001-实施基线.md) 为准。

> **2026-10-30 实施更新**：界面已全部改为 AppKit（状态栏/设置窗口/详情面板），移除 SwiftUI 依赖；菜单栏自适应刷新（面板/激活 1 秒、空闲 2 秒）、D 渲染与 AppKit 面板/设置的内存与 CPU 数据见 [ADR 002](adr/002-极致性能与AppKit重构.md) 与[性能优化方案](性能优化方案-2026-10-29.md)。下文保留原始架构描述；冲突处以 ADR 002 与代码为准。

## 1. 架构结论

Flowatt 由两个可执行体组成，职责严格分开：

- Flowatt.app：普通用户权限，负责菜单栏界面和所有只读采集（网速、整机功耗、电池、风扇转速、温度）
- FlowattHelper：root 权限的 launchd 守护进程，只做一件事：写 SMC 的风扇相关 key，把风扇切到最大转速或恢复自动

其余关键决定：

- 状态栏用 AppKit 的 NSStatusItem，下拉面板用 NSPanel 承载 AppKit NSViewController，并使用 Liquid Glass（NSGlassEffectView）；不用 MenuBarExtra（见 ADR-1/ADR 002）
- Swift 6.4、严格并发、@Observable，零第三方依赖
- 不启用 App Sandbox，启用 Hardened Runtime，只构建 arm64
- 业务逻辑与硬件访问分离：逻辑放进可以在命令行用 swift test 运行的 Swift Package，硬件访问藏在协议后面。agent 没有实机也能验证大部分代码

## 2. 平台基线

| 项 | 基线 | 说明 |
| --- | --- | --- |
| 系统 | macOS 27 “Golden Gate” | 2026-09-14 发布；部署目标 27.0，不兼容更早系统 |
| Xcode | 27.x | 27.0 于 2026-09-14 发布，27.1 于 2026-10-15 发布；需要 macOS Tahoe 26.6 以上、Apple silicon 的开发机 |
| Swift | 6.4 | 随 Xcode 27 提供 |
| 架构 | arm64 | 不构建 Intel 和 Universal |
| 沙盒 | 不启用 | 要直接访问 SMC 并注册 root 守护进程 |
| 加固运行时 | 开启 |  |
| 分发 | 只开源代码，不分发签名构建 | 见需求文档第 10 节 |

以上版本信息来自搜索结果摘要。开发开始时，先在实机用 `sw_vers`、`xcodebuild -version`、`swift --version` 核对。

## 3. 总体结构

```
Flowatt.app            (user process, unprivileged)
├── App layer          AppDelegate · StatusItemController x2 · MenuBarPanel · SettingsWindow · AboutWindow
├── Feature layer      NetworkFeature · PowerFeature · FanFeature   (@Observable, @MainActor)
├── Core layer         SamplingScheduler · RateCalculator · RingBuffer · Formatters
└── Platform layer     NetCounters(sysctl) · SMCReader · BatteryReader · HelperClient(XPC)
        │
        │  XPC (both ends verify the peer's code-signing requirement)
        ▼
FlowattHelper          (root LaunchDaemon, registered through SMAppService)
├── XPCListener
├── FanController      (state machine: Idle / Unlocking / Holding / Restoring / Failed)
├── SMCWriter
├── Watchdog           (restore automatic mode on disconnect, lease expiry, SIGTERM, SIGINT)
└── WakeObserver       (restore automatic mode on sleep and wake)
```

## 4. 代码组织

```
Flowatt/
├── Package.swift         单一构建图，Xcode 可直接打开
├── Config/               Shared.xcconfig · Local.xcconfig (git-ignored: BUNDLE_PREFIX, TEAM_ID)
├── App/                  Flowatt.app target
├── Helper/               FlowattHelper target (command line tool)
├── Tools/                flowatt-probe (read-only) · fan-poc (root, writes), dev-only CLIs
├── Packages/
│   ├── FlowattCore/      models, rate math, formatters, ring buffer, state machines
│   ├── FlowattPlatform/  sysctl, IOKit/SMC, SystemConfiguration, XPC adapters behind protocols
│   └── FlowattShared/    XPC protocol and DTOs used by both app and helper
├── docs/                 the companion documents as Markdown, plus docs/adr/
├── LICENSE               MIT
└── README.md
```

依赖规则（违反视为缺陷）：

- FlowattCore 只依赖 Foundation，不依赖 IOKit、AppKit
- FlowattPlatform 依赖 Core 和 Shared，封装 sysctl、IOKit、SystemConfiguration、XPC，对外只暴露协议
- FlowattShared 只放 XPC 协议和跨进程数据类型，保持极小
- App 依赖以上三者；Helper 依赖 Shared 和 Platform 中的 SMC 部分
- 依赖只能向下，不能反向；IOKit 只能出现在 Platform 里

## 5. 运行时数据流

采样与展示：

1. SamplingScheduler 每秒触发一次（功率每 2 秒），各数据源读取原始数据
2. Core 把原始数据转成 Sendable 的值类型快照：NetworkSample、PowerSample、FanSample
3. 快照回到 MainActor，更新 @Observable 的 Feature 模型
4. StatusItemController 只在呈现值变化时更新状态栏图像/无障碍属性（自适应 1s/2s）；AppKit 面板由 ObservationRefresher 观察 @Observable 模型刷新
5. 面板没打开时，只采状态栏所需的数据；打开后才启用折线图缓冲、分网卡速率和电池明细

开启最大风扇：

1. 用户点开关，FanFeature 先检查 Helper 的注册状态（SMAppService 的 status）
2. 未注册或待批准：引导用户到系统设置的登录项里批准
3. 已就绪：HelperClient 通过 XPC 请求“最大转速，租约 15 秒”
4. Helper 的 FanController 按《数据源与硬件接口规格》里的协议执行：探测、直接写入、必要时 Ftst 解锁、写目标转速、持续维持
5. App 每 5 秒续租并读取回报状态；界面在“正在启用（首次可能要数秒）”“已全速”“失败”之间切换

恢复自动：用户关闭开关、App 退出、XPC 断开、租约到期、Helper 收到 SIGTERM 或 SIGINT，任一发生，Helper 立即把每个风扇恢复为自动。

## 6. 风扇控制器状态机

| 状态 | 含义 | 离开条件 |
| --- | --- | --- |
| Idle | 系统自动，无强制 | 收到“最大”请求 → Unlocking |
| Unlocking | 正在切到手动，必要时 Ftst 解锁，最长约 10 秒 | 模式写入成功并回读确认 → Holding；超时 → Failed |
| Holding | 已手动并维持最大转速，每秒校验 | 触发恢复条件 → Restoring；被系统回收 → 重新断言（连续超限 → Failed） |
| Restoring | 逐个风扇写回自动，再清除 Ftst | 完成 → Idle |
| Failed | 失败：不支持、被拒、被回收超限 | 自动恢复为系统自动，上报原因，回到 Idle |

时间参数（超时、重试间隔、校验周期）都做成常量，初始值取自社区资料，必须在实机上校准。

## 7. 关键设计决策

### ADR-1 状态栏与面板：NSStatusItem + NSPanel

- 原因：MenuBarExtra 不能可靠识别右键；动态增删状态栏项时用 isInserted 会触发主菜单更新循环；把会实时变化的文本视图直接放进状态栏项会塌缩成零宽度。功率和网速均使用预栅格化 NSImage；网速为双行，功率为基线对齐的紧凑单行。普通读数保持固定宽度，仅功率超出两位数和强制风扇标记需要额外空间；仅在显示内容变化时更新图像。原生 NSStatusBarButton 保留点击、系统着色和辅助功能标签
- 面板：无边框、不抢焦点的 NSPanel，定位在状态栏项正下方，没有箭头，外观对齐系统 Wi-Fi 面板；需要自己实现点击外部关闭、Esc 关闭，以及全屏 App 和多显示器下的定位
- 面板内容使用自然高度的 VStack，不包含 ScrollView；通过 onGeometryChange 将内容尺寸传回 AppKit，数据变化时沿菜单栏锚点重新定位。底部入口横排；设置和关于复用同一个 NSWindow，以显式选择状态切换内容
- 放弃的方案：MenuBarExtra 的 window 样式（最简单，但缺右键和可编程控制）；NSPopover（带箭头，动态改尺寸不稳）
- 退路：若 M1 验证发现 NSPanel 的玻璃效果或定位不理想，退回 NSPopover，它会自动获得系统外观

### ADR-2 特权 helper：SMAppService 守护进程 + XPC

- 原因：Apple 对 macOS 13 以上推荐用 SMAppService 取代 SMJobBless；helper 的 plist 放在 App 包的 Contents/Library/LaunchDaemons 下，由系统校验签名；XPC 两端用 setCodeSigningRequirement 系列接口互相校验；首次需要用户在系统设置的登录项里批准
- 放弃的方案：sudoers 免密规则（要改系统配置，权限边界太粗）；自建 Unix socket 守护进程（要自己做鉴权）
- 待验证：本机开发签名能否完成注册与批准，还是必须 Developer ID（里程碑 M0.4）

### ADR-3 Helper 是风扇状态的唯一真相

App 只发“意图 + 租约”，Helper 负责执行和维持，并随时可以独立恢复自动。这样即使 App 崩溃或卡死，风扇也不会被留在强制状态。

### ADR-4 采集都在 App 内，且只用轻量接口

网速、功耗、电池、转速、温度全部在无特权的 App 内读取。首版不用 powermetrics（需要 root、开销大）和 IOReport（实现复杂）。

### ADR-5 Liquid Glass 的使用方式

系统控件优先，它们在新 SDK 上自动获得玻璃外观。只在浮动层（面板外壳）使用 `NSGlassEffectView`；同一容器内的多个玻璃元素使用 `NSGlassEffectContainerView` 合并；玻璃不叠玻璃，内容区不再铺玻璃。具体接口以 macOS 27 SDK 为准。

### ADR-6 设置与开机自启

设置存 UserDefaults（AppKit 视图通过 `Preferences` 模型读写），开机自启用 SMAppService 的 mainApp。

### ADR-7 零第三方依赖

不引入 Sparkle、SwiftLint 等；格式化用工具链自带的 swift-format。

## 8. 并发模型

- App target 开启 Approachable Concurrency，并把 Default Actor Isolation 设为 MainActor；Packages 不设，保持与 actor 无关
- 阻塞式系统调用（sysctl、IOKit、同步 XPC）一律放进 @concurrent 的 async 函数或专用 actor，不在主线程执行
- 采样结果是 Sendable 的值类型快照，跨 actor 传递，不共享可变状态
- SamplingScheduler 用结构化并发：每个数据源一个子任务，用 Task.sleep 的 tolerance 版本定时，停止时取消
- Helper 里 FanController 是 actor，XPC 回调桥接成 async，所有写 SMC 的操作串行执行
- 禁止：DispatchQueue.main.async；无理由的 Task.detached；未经注释和审查的 @unchecked Sendable 与 nonisolated(unsafe)

## 9. 安全设计

- Helper 只暴露三个方法：请求模式（自动或最大，带租约秒数）、查询状态、恢复自动。不提供任意 SMC key 的读写
- 目标转速只允许等于该风扇的最大值，并校验落在 \[最小值, 最大值\] 内
- 代码签名要求双向校验：Helper 只接受本 App，App 只信任本 Helper
- 租约：App 每 5 秒续租，Helper 15 秒收不到就恢复自动，App 卡死也能触发
- 不联网、无遥测、无动态加载代码
- macOS 27 的 launchd 不再加载带隔离属性（quarantine）的 plist。本地构建的 App 包没有该属性；如果把构建产物下载后使用，helper 可能加载失败，README 要说明从源码本地构建
- 与 Macs Fan Control、TG Pro、Stats 的风扇控制同时运行会争抢 SMC key，README 要提醒不要同时使用

## 10. 性能与能耗

- 全局只有一个调度器；网速采样默认每秒、功率默认 2 秒，使用带容差的定时；菜单栏显示自适应刷新（面板打开/App 激活 1 秒，空闲 2 秒）
- 状态栏图像只在呈现值变化时重建（2x 位图预栅格化，快照只 blit；SF Symbol/文本属性缓存）；每次状态项更新约 1.7% CPU/项/秒，刷新节流 + D 渲染把 Release idle CPU 从 2.08% 降到 1.17%
- 面板内容在打开时才构建，关闭后释放；折线图用固定长度的环形缓冲（约 300 个点）；面板/设置全部 AppKit 后使用后 footprint 约 29–31 MB（原 SwiftUI 37–38 MB）
- SMC 连接只打开一次并复用，每次只读需要的几个 key
- 系统休眠时暂停采样，唤醒后丢弃第一次采样（计数器可能跳变）
- 目标：菜单栏空闲 footprint <30 MB、空闲 CPU 平均 <1%、启动 <1 秒、Release 包 <5 MB；实测（2026-10-30）：idle 16–17 MB、CPU ≈1.17%、启动 ≈0.20 s、Release 包（strip 后估算）≈1.66 MB；详见验收记录/性能优化方案

## 11. 可测试性

- 在边界处定义协议：NetCounterSource、SMCClient、BatterySource、HelperConnection，测试用假实现替换
- 速率计算、计数器回绕、单位格式化、风扇状态机、功耗兜底公式都放在 Core，可用 swift test 在命令行运行
- 把真机采集的 SMC 和 AppleSmartBattery 数据脱敏后存为测试夹具，用于回放
- 需要实机和人工的部分（风扇是否真的升速、登录项批准、菜单栏溢出）写进 Agent 开发指南里的人工测试清单

## 12. 风险与降级

| 风险 | 影响 | 应对 |
| --- | --- | --- |
| Ftst 解锁是未文档化机制，系统更新可能改变 | 风扇控制失效 | M0 先验证；失败则降级为只显示转速，并提示“此机型或系统不支持” |
| 部分机型（含部分 M3 系列）风扇控制受硬件限制，只在高负载时升速 | 开关不生效 | 设置后回读转速，若约 20 秒内未达到最大值的 80%，提示“系统限制了风扇控制”（数值为初始值） |
| 守护进程注册可能要求 Developer ID 签名 | 自用开源可能受阻 | M0.4 先验证，需要时由你决定是否加入 Apple Developer Program |
| 各机型的 SMC key 不同 | 读不到整机功耗 | 能力探测加估算兜底，读不到的项直接隐藏 |
| 网络计数器 32 位回绕、低速批量更新 | 速度跳变或低速不准 | 按数据源规格处理回绕，低速允许显示 0 |
| macOS 27 新增菜单栏溢出按钮 | 状态栏项可能被收进溢出区 | 再次启动 App 即打开设置；M4 实测 |
| macOS 27 默认隐藏菜单项图标 | 右键菜单图标消失 | 菜单只用文字 |
| Stats 自述其风扇控制处于 legacy 状态，不再更新 | 不能照抄其实现 | 以社区文档的最新协议为准，并在实机验证 |

## 13. 参考资料

- [macOS 27 Golden Gate 发行说明](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes.md)：菜单项图标默认隐藏、launchd 不再加载带隔离属性的 plist、SwiftUI 的 @State 新实现（已读全文）
- [Xcode 27 发布说明解读](https://blakecrosley.com/blog/xcode-27-release) 与 [Apple 开发者动态：Xcode 27.1](https://developer.apple.com/news/releases?id=10152026a)：版本与日期（仅读搜索摘要）
- [FontSwitch](https://github.com/jptorodev/FontSwitch)、[SiliconScope wiki](https://github.com/kennss/SiliconScope/wiki)：NSStatusItem 加 NSPanel 的做法，以及 MenuBarExtra 的限制
- [RouteMaster](https://github.com/arastouart/RouteMaster)：SMAppService 守护进程加 XPC 双向签名校验的示例；[Apple 开发者论坛](https://developer.apple.com/forums/thread/801222)：不用 SMJobBless 的特权 helper
- [CurveFan](https://github.com/BeastOrange/CurveFan)：Swift 6.4、特权守护进程、退出和收到信号时恢复自动的同类实现
- [Liquid Glass 最佳实践（社区整理）](https://dev.to/diskcleankit/liquid-glass-in-swift-official-best-practices-for-ios-26-macos-tahoe-1coo)
- [Stats 的 README](https://raw.githubusercontent.com/exelban/stats/master/README.md)：MIT 许可，并说明风扇控制处于 legacy 状态
