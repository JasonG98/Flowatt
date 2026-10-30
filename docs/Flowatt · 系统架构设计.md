# Flowatt · 系统架构设计

实施版 v0.3 · 2026-10-30 · 配套文档：需求文档、数据源与硬件接口规格、开发规范、Agent 开发指南。实施差异以 [ADR 002](adr/002-极致性能与AppKit重构.md) 与当前代码为准；本版已按 2026-10-30 simplify 后的实现回写，历史决策见 [ADR 001](adr/001-实施基线.md)。

> **2026-10-30 实施更新**：界面已全部改为 AppKit（状态栏/设置窗口/详情面板），移除 SwiftUI 依赖；菜单栏自适应刷新（面板/激活 1 秒、空闲 2 秒）、D 渲染与 AppKit 面板/设置的内存与 CPU 数据见 [ADR 002](adr/002-极致性能与AppKit重构.md) 与[性能优化方案](性能优化方案-2026-10-29.md)；本轮 simplify 的代码/文档变更与验证证据见[简化记录](简化记录-2026-10-30.md)，审查项处置见[审查报告附录](审查报告-2026-10-29.md#10-处置记录2026-10-30-simplify-后)。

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
| 系统 | macOS 27 “Golden Gate” | 2026-09-14 发布；部署目标 27.0，不兼容更早系统。本机 2026-10-29 21:28 已升级到 27.2 (26B123)，验收记录的环境行保留 27.0.1 历史值并加状态注 |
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
├── App/FlowattApp.swift     AppDelegate：生命周期、主菜单、设置窗口、睡眠/唤醒与屏幕变化通知
├── App/Services/            AppModel · FanControlModel · HelperClient · LoginItemController
│                            PowerDetailStore · Preferences（@Observable, MainActor）
├── App/Support/             StatusItemController ×2 · MenuBarPanel（NSPanel 宿主）
│                            Support/Panel/（网络/功率 AppKit 面板）· 预栅格化状态栏图像
├── App/AppKitSettings/      原生设置窗口（四页侧栏）+ 关于页 + 风扇三步指引 sheet
├── Packages/FlowattCore/    FanController(actor 状态机) · DisplayFormat · History(RingBuffer)
│                            NetworkSample · PowerSample
├── Packages/FlowattPlatform/ SamplingService(actor) · NetworkSource · SmartBatterySource
│                            SMCClient/SMCCodec · FanSMCHardware · PowerEvents · SigningPolicy
├── Packages/FlowattShared/  XPC 协议与跨进程 DTO
└── Packages/FlowattC/       sysctl/IOKit/SMC 的 C ABI 桥（不含产品逻辑）
        │
        │  XPC（两端都在 resume 前校验 peer 代码签名约束）
        ▼
FlowattHelper          (root LaunchDaemon, registered through SMAppService)
├── HelperListener / HelperSession   连接登记、owner 生成、三种受限 RPC（v2）
├── FanController(actor)             状态机：automatic / enabling / maximum / restoring / failed
├── FanSMCHardware                   预检、写入、回读、Ftst 解锁/恢复（经 internal SMCWriteSource）
├── PowerEvents                      睡眠/唤醒恢复自动
└── 每秒 watchdog tick + SIGTERM/SIGINT 处理（fail-safe 恢复自动）
```

## 4. 代码组织

```
Flowatt/
├── Package.swift         单一构建图，Xcode 可直接打开
├── Config/               Info.plist · io.flowatt.helper.plist · Local.env.example（Local.env git-ignored）
├── App/                  Flowatt.app target：FlowattApp.swift · AppKitSettings/ · Services/ · Support/
├── Helper/               FlowattHelper target（XPC listener + FanController + 信号/睡眠恢复）
├── Tools/Probe/          flowatt-probe（只读硬件诊断，不写入）
├── Packages/
│   ├── FlowattCore/      models, rate math, formatters, ring buffer, state machines
│   ├── FlowattPlatform/  sysctl, IOKit/SMC, SystemConfiguration, XPC adapters behind protocols
│   ├── FlowattShared/    XPC protocol and DTOs used by both app and helper
│   └── FlowattC/         C ABI 桥（ioctl/sysctl、SMC、电源事件）
├── Tests/                FlowattCoreTests · FlowattPlatformTests · FlowattAppTests
├── script/               build_and_run.sh · check.sh · signing.sh · tests/
├── docs/                 companion documents, docs/adr/, docs/evidence/
├── LICENSE               MIT
└── README.md
```

依赖规则（违反视为缺陷）：

- FlowattCore 只依赖 Foundation，不依赖 IOKit、AppKit
- FlowattPlatform 依赖 Core、Shared 和 FlowattC，封装 sysctl、IOKit、SystemConfiguration、XPC，对外只暴露协议
- FlowattShared 只放 XPC 协议和跨进程数据类型，保持极小
- App 依赖以上三者；Helper 依赖 Shared 和 Platform 中的 SMC/电源事件部分
- 依赖只能向下，不能反向；IOKit 只能出现在 Platform 和 C 桥里

## 5. 运行时数据流

采样与展示：

1. AppModel 是唯一采样调度者：一个带 tolerance 的 1 秒 Task 循环；网速按 `Preferences.networkInterval`（默认 1 秒）、功率按 `powerInterval`（默认 2 秒）节流各自读取。
2. SamplingService 是 actor：先处理接口切换/基线重置，再按需读 PSTR/PDTR/AppleSmartBattery/风扇/温度，返回 Sendable 值类型快照（NetworkSample、PowerSample、FanSample）。
3. 快照回到 MainActor，更新 @Observable 模型（AppModel/FanControlModel/PowerDetailStore/Preferences）。
4. StatusItemController 先用 Equatable 呈现值门控（网络图内容/文本、功率 Display/Text），只在变化时重建预栅格化位图或写无障碍/toolTip；菜单栏刷新自适应 1 s/2 s，事件路径（激活、面板、设置、配置、风扇状态）即时刷新。
5. AppKit 面板控制器经 ObservationRefresher 观察模型；打开功率面板先 await PowerDetailStore 的一次性详情读取（不建额外定时器）；面板关闭即释放控制器。
6. 面板没打开时只采状态栏所需数据；打开后才启用曲线缓冲、分网卡速率、电池与风扇明细。

开启最大风扇：

1. 用户点开关，FanControlModel 检查 hasCertificate 与 `SMAppService.daemon` 注册状态（状态由 AppModel 在后台探针读取后在 MainActor 应用）。
2. 未注册或待批准：发起注册并引导用户到系统设置的登录项里批准；等待期间挂起意图，可取消，超过 5 分钟清除。
3. 已就绪：HelperClient 通过 XPC 请求“最大转速，租约 15 秒”；请求前先读一次状态以识别旧版助手。
4. Helper 的 FanController(actor) 按《数据源与硬件接口规格》执行：预检、写目标转速/手动模式、必要时 Ftst 解锁、回读确认、持续维持；App 每 5 秒续租并读取回报状态。
5. helper 的拒绝以“返回当前状态 + message”表达（不抛错），App 将其转成可见 error；注册被外部撤销时回落到可重新授权状态。界面在“正在启用（首次可能要数秒）”“已全速”“失败/未确认恢复”之间切换。

恢复自动：用户关闭开关、App 退出、XPC 断开、租约到期、系统睡眠/唤醒、Helper 收到 SIGTERM 或 SIGINT，任一发生，Helper 走同一恢复路径；App 侧 stop()/checkRecovery() 在恢复未确认期间禁止重新开启。

## 6. 风扇控制器状态机

`FanControlStatus.phase`（版本化 JSON，v2）：

| 状态 | 含义 | 离开条件 |
| --- | --- | --- |
| automatic | 系统自动，无强制 | 收到“最大”请求 → enabling；恢复确认完成 → 保持 automatic |
| enabling | 正在切到手动，必要时 Ftst 解锁，最长约 10 秒 | 模式写入成功并回读确认 → maximum；超时/失败 → failed |
| maximum | 已手动并维持最大转速，每秒校验 | 触发恢复条件 → restoring；被系统回收 → 重新断言（连续超限 → failed） |
| restoring | 逐个风扇写回自动、清除 Ftst 并回读确认 | 确认完成 → automatic；失败保留 restoring 并在 watchdog tick 重试 |
| failed | 失败：不支持、被拒、被回收超限 | 自动恢复为系统自动，上报原因，回到 automatic |

补充约束（当前实现）：租约 15 秒、5 秒续租，单 owner；恢复失败保留未确认状态并重试；`remainingSeconds` 只表达用户设定的定时恢复，续租不延长它。时间参数（超时、重试间隔、校验周期）为常量，必须在实机上校准。

## 7. 关键设计决策

### ADR-1 状态栏与面板：NSStatusItem + NSPanel

- 原因：MenuBarExtra 不能可靠识别右键；动态增删状态栏项时用 isInserted 会触发主菜单更新循环；把会实时变化的文本视图直接放进状态栏项会塌缩成零宽度。功率和网速均使用预栅格化 NSImage；网速为双行，功率为基线对齐的紧凑单行。普通读数保持固定宽度，仅功率超出两位数和强制风扇标记需要额外空间；仅在显示内容变化时更新图像。原生 NSStatusBarButton 保留点击、系统着色和辅助功能标签
- 面板：无边框、不抢焦点的 NSPanel，定位在状态栏项正下方，没有箭头，外观对齐系统 Wi-Fi 面板；需要自己实现点击外部关闭、Esc 关闭，以及全屏 App 和多显示器下的定位
- 面板内容全部 AppKit：`PanelContentViewController` 子类（网络/功率）经 `MenuBarPanel` 以 `contentViewController` 宿主，`fittingSize`/`onContentSizeChange` 驱动尺寸，数据变化时沿菜单栏锚点重新定位；无 ScrollView。底部入口横排；设置与关于复用同一个原生窗口（720×440，左侧四页侧栏：通用/网络/功率与风扇/关于）
- 放弃的方案：MenuBarExtra 的 window 样式（最简单，但缺右键和可编程控制）；NSPopover（带箭头，动态改尺寸不稳）；SwiftUI 面板/设置（Phase B1/B2 已整体迁移到 AppKit，见 ADR 002）
- 历史退路：曾计划若 M1 验证发现 NSPanel 的玻璃效果或定位不理想则退回 NSPopover；Phase B2 实测可行，该退路不再适用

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

不引入 Sparkle、SwiftLint 等；格式化用工具链自带的 swift-format（`script/check.sh` 以 `swift format lint --strict` 强制）。

## 8. 并发模型

- App target 开启 Approachable Concurrency，并把 Default Actor Isolation 设为 MainActor；Packages 不设，保持与 actor 无关
- 阻塞式系统调用（sysctl、IOKit、同步 XPC、SMAppService.status）一律放进 @concurrent 的 async 函数或专用 actor，不在主线程执行；SMAppService 状态只把 Int rawValue 送回 MainActor
- 采样结果是 Sendable 的值类型快照，跨 actor 传递，不共享可变状态
- App 只有一个采样 Task（tolerance 定时；pause/wake 时取消并重建 generation）；SamplingService 是 actor，串行执行网络/功率/详情读取。没有“每数据源一个子任务”
- Helper 里 FanController 是 actor，XPC 回调桥接成 async，所有写 SMC 的操作串行执行；SMCClient 用 NSLock 串行化连接、缺失 key 缓存与 C 调用
- 已注释的 @unchecked Sendable 同步边界：SMCClient（NSLock）、ReplyGate（NSLock，保证 continuation 只 resume 一次）、HelperSession/HelperListener（NSLock，连接登记）
- XPC 3 秒超时用 `DispatchQueue.global(qos: .utility).asyncAfter` 兜底，与 reply/error 通过 ReplyGate 竞争，只会 resume 一次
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

- 全局只有一个采样循环；网速采样默认每秒、功率默认 2 秒，使用带容差的定时；菜单栏显示自适应刷新（面板打开/App 激活 1 秒，空闲 2 秒）
- 状态栏图像只在呈现值变化时重建（2x 位图预栅格化，快照只 blit；SF Symbol/文本属性缓存）；Phase A 实测 idle CPU 从 2.08% 降到 1.17%，仍高于 <1% 目标
- 面板内容在打开时才构建，关闭后释放；折线图用固定长度的环形缓冲（网速 61 点/60 秒、功率 301 点/5 分钟）；面板/设置全部 AppKit 后，使用后 footprint 约 30–31 MB（原 SwiftUI 37–38 MB），仍略高于 <30 MB 目标
- SMC 连接只打开一次并复用，每次只读需要的几个 key
- 系统休眠时暂停采样，唤醒后丢弃第一次采样（计数器可能跳变）
- 目标与实测（2026-10-30 Phase A–C，Release ad-hoc/无 helper）：idle footprint 16–17 MB ✓、打开设置峰值 31–32 / 关闭 +40 s 30 MB ✗、网络面板 28 / 关闭 +40 s 29 MB、功率面板 30–31 / 关闭 +40 s 31 MB ✗、idle CPU 1.17% ✗、启动 0.19–0.21 s ✓、Release 包 strip+签名估算 ≈1.59 MiB ✓；24 小时趋势未验收。详见[验收记录](验收记录.md)与[简化记录](简化记录-2026-10-30.md)

## 11. 可测试性

- 在边界处定义协议并用假实现替换：NetCounterSource、BatterySource、SMCReadingSource / SMCWriteSource（Platform internal）、FanHardware（Core）、FanHelperClient（App）。SMC 写路径通过 internal SMCWriteSource 注入，App target 无法触达任意 key 写入
- 速率计算、计数器回绕、单位格式化（含跨档舍入与十进制 half-up）、风扇状态机、功耗兜底公式都放在 Core/Platform，可用 swift test 在命令行运行（当前 108 项：App 58 / Platform 25 / Core 25）
- 把真机采集的 SMC 和 AppleSmartBattery 数据脱敏后存为测试夹具，用于回放；当前 battery/fan 假实现测试使用手工属性字典，真实 ioreg/SMC 录制夹具仍未纳入（P2-9/P3-8 遗留项）
- 需要实机和人工的部分（风扇是否真的升速、登录项批准、菜单栏溢出）写进 Agent 开发指南里的人工测试清单

## 12. 风险与降级

| 风险 | 影响 | 应对 |
| --- | --- | --- |
| Ftst 解锁是未文档化机制，系统更新可能改变 | 风扇控制失效 | M0 先验证；失败则降级为只显示转速，并提示“此机型或系统不支持” |
| 部分机型（含部分 M3 系列）风扇控制受硬件限制，只在高负载时升速 | 开关不生效 | 设置后回读转速，若约 20 秒内未达到最大值的 80%，提示“系统限制了风扇控制”（数值为初始值） |
| 守护进程注册可能要求 Developer ID 签名 | 自用开源可能受阻 | M0.4 先验证，需要时由你决定是否加入 Apple Developer Program |
| 各机型的 SMC key 不同 | 读不到整机功耗 | 能力探测加估算兜底，读不到的项显示“—”（需求 P-3 原文为隐藏，实现偏差见需求实现状态注） |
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
